import Foundation
import SwitchinToshCore

@MainActor
final class ActionRouter {
    struct DispatchResult {
        let acknowledgement: Acknowledgement
        let result: ActionResult
    }

    private struct CachedResult {
        let payloadDigest: String
        let result: ActionResult
    }

    private struct InFlight {
        let payloadDigest: String
        let task: Task<ActionResult, Never>
    }

    private let registry: CapabilityRegistry
    private let clock: CoreClock
    private let snapshotProvider: () -> StateSnapshot?
    private var authenticatedSessions: Set<SessionID> = []
    private var cache: [RequestID: CachedResult] = [:]
    private var inFlight: [RequestID: InFlight] = [:]

    init(
        registry: CapabilityRegistry,
        clock: CoreClock = SystemClock(),
        snapshotProvider: @escaping () -> StateSnapshot?
    ) {
        self.registry = registry
        self.clock = clock
        self.snapshotProvider = snapshotProvider
    }

    func authenticate(sessionID: SessionID) {
        authenticatedSessions.insert(sessionID)
    }

    func revoke(sessionID: SessionID) {
        authenticatedSessions.remove(sessionID)
    }

    func dispatch(_ request: ActionRequest) -> DispatchResult {
        let acceptedAt = clock.now()
        if let replay = replay(for: request, at: acceptedAt) { return replay }
        let result = preflight(request, at: acceptedAt) ?? perform(request, at: acceptedAt)
        return remember(result, for: request, acceptedAt: acceptedAt)
    }

    func dispatchAsync(_ request: ActionRequest) async -> DispatchResult {
        let acceptedAt = clock.now()
        if let replay = replay(for: request, at: acceptedAt) { return replay }
        if let pending = inFlight[request.requestID] {
            guard pending.payloadDigest == request.payloadDigest else {
                return mismatch(request, at: acceptedAt)
            }
            let result = await pending.task.value
            return DispatchResult(
                acknowledgement: Acknowledgement(requestID: request.requestID, acceptedAt: acceptedAt, duplicate: true),
                result: result
            )
        }
        if let rejection = preflight(request, at: acceptedAt) {
            return remember(rejection, for: request, acceptedAt: acceptedAt)
        }
        let task = Task { @MainActor in await self.performAsync(request) }
        inFlight[request.requestID] = InFlight(payloadDigest: request.payloadDigest, task: task)
        let result = await task.value
        inFlight.removeValue(forKey: request.requestID)
        return remember(result, for: request, acceptedAt: acceptedAt)
    }

    private func replay(for request: ActionRequest, at acceptedAt: Timestamp) -> DispatchResult? {
        guard let cached = cache[request.requestID] else { return nil }
        guard cached.payloadDigest == request.payloadDigest else { return mismatch(request, at: acceptedAt) }
        return DispatchResult(
            acknowledgement: Acknowledgement(requestID: request.requestID, acceptedAt: acceptedAt, duplicate: true),
            result: cached.result
        )
    }

    private func mismatch(_ request: ActionRequest, at acceptedAt: Timestamp) -> DispatchResult {
        DispatchResult(
            acknowledgement: Acknowledgement(requestID: request.requestID, acceptedAt: acceptedAt),
            result: ActionResult(requestID: request.requestID, outcome: .failure(CoreError(code: .invalidInput)), completedAt: acceptedAt)
        )
    }

    private func remember(_ result: ActionResult, for request: ActionRequest, acceptedAt: Timestamp) -> DispatchResult {
        cache[request.requestID] = CachedResult(payloadDigest: request.payloadDigest, result: result)
        if cache.count > TransportPolicy.eventCacheCapacity,
           let oldest = cache.keys.min(by: { $0.rawValue < $1.rawValue }) {
            cache.removeValue(forKey: oldest)
        }
        return DispatchResult(acknowledgement: Acknowledgement(requestID: request.requestID, acceptedAt: acceptedAt), result: result)
    }

    private func preflight(_ request: ActionRequest, at timestamp: Timestamp) -> ActionResult? {
        if !authenticatedSessions.contains(request.sessionID) {
            return failure(request, code: .disconnectedHost, at: timestamp)
        }
        if request.isExpired(at: timestamp) {
            return failure(request, code: .staleRequest, at: timestamp)
        }
        if snapshotProvider()?.connectionState != .connected {
            return failure(request, code: .disconnectedHost, at: timestamp)
        }
        guard let capability = registry.capability(request.capabilityID) else {
            return failure(request, code: .unavailableCapability, at: timestamp)
        }
        guard capability.availability == .available else {
            return failure(request, code: capability.availability == .permissionRequired ? .deniedPermission : .unavailableCapability, at: timestamp)
        }
        guard capability.supportedActions.contains(request.actionName) else {
            return failure(request, code: .invalidInput, at: timestamp)
        }
        if let permissionID = capability.permissionID,
           registry.permissionState(permissionID) != .granted {
            return failure(request, code: .deniedPermission, at: timestamp)
        }
        return nil
    }

    private func perform(_ request: ActionRequest, at timestamp: Timestamp) -> ActionResult {
        do {
            let value = try registry.performAction(capabilityID: request.capabilityID, actionName: request.actionName, input: request.input)
            return ActionResult(requestID: request.requestID, outcome: .success(value), completedAt: timestamp)
        } catch let error as CoreError {
            return ActionResult(requestID: request.requestID, outcome: .failure(error), completedAt: timestamp)
        } catch {
            return failure(request, code: .internalFailure, at: timestamp)
        }
    }

    private func performAsync(_ request: ActionRequest) async -> ActionResult {
        do {
            let value = try await registry.performActionAsync(capabilityID: request.capabilityID, actionName: request.actionName, input: request.input)
            return ActionResult(requestID: request.requestID, outcome: .success(value), completedAt: clock.now())
        } catch let error as CoreError {
            return ActionResult(requestID: request.requestID, outcome: .failure(error), completedAt: clock.now())
        } catch {
            return failure(request, code: .internalFailure, at: clock.now())
        }
    }

    private func failure(_ request: ActionRequest, code: CoreErrorCode, at timestamp: Timestamp) -> ActionResult {
        ActionResult(requestID: request.requestID, outcome: .failure(CoreError(code: code)), completedAt: timestamp)
    }
}
