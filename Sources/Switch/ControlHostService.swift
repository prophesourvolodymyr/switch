import Foundation
import Combine
import DeckHostKit
import DeckModules
import SwitchinToshCore

@MainActor
final class ControlHostService: ObservableObject {
    @Published private(set) var state: HostConnectionState = .unpaired
    @Published private(set) var hostIdentity: DeviceIdentity
    @Published private(set) var snapshot: StateSnapshot?
    @Published private(set) var pendingPairing: PairingAttempt?
    @Published private(set) var catalogResponse: CatalogResponse?
    @Published private(set) var terminalControlEnabled: Bool

    let settingsBridge: SettingsStoreBridge
    let secretStore: SecretStore
    private(set) var transportListener: TransportHost?
    let clock: CoreClock
    let capabilityRegistry: CapabilityRegistry
    let pairingCoordinator: PairingCoordinator
    let packageLifecycleManager: PackageLifecycleManager
    let marketplaceCatalogClient: MarketplaceCatalogClient?
    let packageArtifactClient: PackageArtifactClient?
    private(set) var actionRouter: ActionRouter?
    let defaultControlAdapter: DefaultControlHostAdapter
    let deckHub: DeckHostHub
    private let defaults: UserDefaults
    private static let terminalControlKey = "deck.terminalControlEnabled"
    private var remoteApprovalWaiters: [PairingAttemptID: CheckedContinuation<Bool, Never>] = [:]
    private var remoteApprovalOutcomes: [PairingAttemptID: Bool] = [:]
    private var started = false

    var pairedDevices: [PairedDevice] { pairingCoordinator.pairedDevices }

    var advertisedEndpoints: [HostEndpoint] {
        guard let address = TailscaleAddress.current(),
              let port = (transportListener as? LocalNetworkHost)?.port else { return [] }
        return [HostEndpoint(host: address, port: port)]
    }

    init(
        secretStore: SecretStore = KeychainSecretStore(),
        settingsBridge: SettingsStoreBridge? = nil,
        transportListener: TransportHost? = nil,
        clock: CoreClock = SystemClock(),
        capabilityRegistry: CapabilityRegistry? = nil,
        hostIdentity: DeviceIdentity? = nil,
        packageLifecycleManager: PackageLifecycleManager? = nil,
        marketplaceCatalogClient: MarketplaceCatalogClient? = nil,
        packageArtifactClient: PackageArtifactClient? = nil,
        defaultControlAdapter: DefaultControlHostAdapter? = nil,
        deckFeatures: [any HostFeature]? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.secretStore = secretStore
        self.settingsBridge = settingsBridge ?? SettingsStoreBridge(secrets: secretStore)
        self.transportListener = transportListener
        self.clock = clock
        self.capabilityRegistry = capabilityRegistry ?? CapabilityRegistry()
        let identity = hostIdentity ?? (try! DeviceIdentity(
            id: try! DeviceID(ProtocolConstants.hostID),
            role: .host,
            displayName: HostProcessIdentity.displayName,
            accountLabel: HostProcessIdentity.accountLabel,
            protocolRange: .initial,
            createdAt: clock.now()
        ))
        self.hostIdentity = identity
        self.pairingCoordinator = PairingCoordinator(
            hostIdentity: identity,
            hostID: try! HostID(identity.id.rawValue),
            secrets: secretStore,
            clock: clock
        )
        self.marketplaceCatalogClient = marketplaceCatalogClient
        self.packageArtifactClient = packageArtifactClient
        let compatibility = HostCompatibilityContext(
            hostID: try! HostID(identity.id.rawValue),
            hostVersion: .initial,
            sdkVersion: .initial,
            platformVersion: .initial
        )
        self.packageLifecycleManager = packageLifecycleManager ?? (try! PackageLifecycleManager(
            artifactStore: InMemoryArtifactStore(),
            compatibility: compatibility,
            clock: clock
        ))
        self.defaultControlAdapter = defaultControlAdapter ?? DefaultControlHostAdapter(clock: clock)
        self.deckHub = DeckHostHub(features: deckFeatures ?? (DeckRegistry.all.compactMap { $0.hostFeature?() } + [WakeHostFeature()]))
        self.defaults = defaults
        self.terminalControlEnabled = defaults.bool(forKey: Self.terminalControlKey)
        self.snapshot = nil
        self.actionRouter = nil
        self.actionRouter = ActionRouter(registry: self.capabilityRegistry, clock: clock) { [weak self] in
            self?.snapshot
        }
        registerDefaultAdapters()
        self.capabilityRegistry.setPermission(.terminal, state: terminalControlEnabled ? .granted : .denied)

        if self.transportListener == nil {
            self.transportListener = try? LocalNetworkHost(identity: identity) { [weak self] channel in
                Task { @MainActor [weak self] in
                    await self?.handleConnection(channel)
                }
            }
        }

        refreshSnapshot()
    }

    private func registerDefaultAdapters() {
        let handler: @Sendable (String, JSONValue) throws -> JSONValue = { [adapter = self.defaultControlAdapter] actionName, input in
            try MainActor.assumeIsolated {
                guard let name = DefaultControlActionName(rawValue: actionName) else {
                    throw CoreError(code: .invalidInput)
                }
                let action = try DefaultControlAction(input: input)
                guard action.name == name else { throw CoreError(code: .invalidInput) }
                return try adapter.perform(action).value()
            }
        }
        capabilityRegistry.registerAdapter(for: .windows, adapter: handler)
        capabilityRegistry.registerAdapter(for: .apps, adapter: handler)
        capabilityRegistry.registerAdapter(for: .workspaces, adapter: handler)
        capabilityRegistry.registerAdapter(for: .media, adapter: handler)
        for info in deckHub.featureInfos {
            capabilityRegistry.registerDeckFeature(info) { [hub = deckHub] action, input in
                try await hub.perform(feature: info.id, action: action, input: input)
            }
        }
    }

    func start() {
        guard !started else { return }
        started = true
        state = pairedDevices.isEmpty ? .unpaired : .connected
        capabilityRegistry.refreshSystemPermissions()
        settingsBridge.writeHostDocument()
        refreshSnapshot()
        defaultControlAdapter.refresh { [weak self] in
            self?.refreshSnapshot()
        }
        guard let transportListener else { return }
        Task { @MainActor [weak self] in
            do {
                try await transportListener.start()
            } catch {
                self?.state = .securityFailure
                self?.refreshSnapshot()
            }
        }
    }

    func stop() {
        started = false
        if let transportListener {
            Task { await transportListener.stop() }
        }
        for continuation in remoteApprovalWaiters.values {
            continuation.resume(returning: false)
        }
        remoteApprovalWaiters.removeAll()
        remoteApprovalOutcomes.removeAll()
        pendingPairing = nil
        state = .unpaired
        refreshSnapshot()
    }

    func beginPairing() -> PairingAttemptDisplay {
        state = .pairing
        let display = pairingCoordinator.beginPairing()
        pendingPairing = nil
        refreshSnapshot()
        return display
    }
    
    func cancelPairing() {
        let attemptID = pairingCoordinator.pendingAttempt?.id
        pairingCoordinator.cancelPairing()
        if let attemptID { resolveRemoteApproval(attemptID, approved: false) }
        pendingPairing = nil
        state = pairedDevices.isEmpty ? .unpaired : .connected
        refreshSnapshot()
    }

    func receivePairing(_ request: PairingRequest) throws -> PairingAttempt {
        let attempt = try pairingCoordinator.receive(request)
        pendingPairing = attempt
        state = .pairing
        refreshSnapshot()
        return attempt
    }

    func approve(_ attemptID: PairingAttemptID) async throws -> PairedDevice {
        let device = try await pairingCoordinator.approve(attemptID)
        resolveRemoteApproval(attemptID, approved: true)
        pendingPairing = nil
        state = .connected
        refreshSnapshot()
        return device
    }

    func reject(_ attemptID: PairingAttemptID) throws {
        try pairingCoordinator.reject(attemptID)
        resolveRemoteApproval(attemptID, approved: false)
        pendingPairing = nil
        state = pairedDevices.isEmpty ? .unpaired : .connected
        refreshSnapshot()
    }

    func revoke(deviceID: DeviceID) async throws {
        try await pairingCoordinator.revoke(deviceID: deviceID)
        try settingsBridge.deleteDeviceSecrets(deviceID)
        if pairedDevices.isEmpty { state = .unpaired }
        refreshSnapshot()
    }

    func setPermission(_ permissionID: PermissionID, state: PermissionGrantState) {
        capabilityRegistry.setPermission(permissionID, state: state)
        defaultControlAdapter.refresh { [weak self] in
            self?.refreshSnapshot()
        }
        refreshSnapshot()
    }

    func setTerminalControl(_ enabled: Bool) {
        terminalControlEnabled = enabled
        defaults.set(enabled, forKey: Self.terminalControlKey)
        capabilityRegistry.setPermission(.terminal, state: enabled ? .granted : .denied)
        refreshSnapshot()
    }

    func registerFixtureAdapter(
        for capabilityID: CapabilityID,
        adapter: @escaping @Sendable (String, JSONValue) throws -> JSONValue
    ) {
        capabilityRegistry.registerFixtureAdapter(for: capabilityID, adapter: adapter)
        refreshSnapshot()
    }


    private func makeEnvelope(_ payload: WirePayload, messageID: RequestID? = nil) throws -> MessageEnvelope {
        let createdAt = clock.now()
        return try MessageEnvelope(
            messageID: messageID ?? (try RequestID(rawValue: UUID().uuidString.lowercased())),
            protocolVersion: .initial,
            kind: payload.kind,
            createdAt: createdAt,
            expiresAt: createdAt.adding(milliseconds: TransportPolicy.actionLifetimeMaximumMilliseconds),
            payload: payload
        )
    }

    private func handleConnection(_ channel: LocalNetworkChannel) async {
        defer { Task { await channel.close() } }
        do {
            let negotiationEnvelope = try await channel.receive()
            guard case .negotiation(let negotiation) = negotiationEnvelope.payload,
                  negotiation.clientRange.negotiates(with: .initial) != nil else {
                throw CoreError(code: .incompatibleVersion)
            }
            let hostNegotiation = ProtocolNegotiation(clientRange: negotiation.clientRange, hostRange: .initial)
            try await channel.send(makeEnvelope(.negotiation(hostNegotiation), messageID: negotiationEnvelope.messageID))

            let firstRequest = try await channel.receive()
            switch firstRequest.payload {
            case .pairingRequest(let request):
                try await handlePairing(request, messageID: firstRequest.messageID, channel: channel)
            case .authenticationRequest(let request):
                try await handleReconnect(request, messageID: firstRequest.messageID, channel: channel)
            default:
                throw CoreError(code: .invalidInput)
            }
        } catch {
            return
        }
    }

    private func handlePairing(
        _ request: PairingRequest,
        messageID: RequestID,
        channel: LocalNetworkChannel
    ) async throws {
        guard request.hostID == (try HostID(hostIdentity.id.rawValue)) else {
            throw CoreError(code: .invalidInput)
        }
        let attempt = try receivePairing(request)
        try await channel.send(makeEnvelope(.pairingResponse(attempt), messageID: messageID))

        let decisionEnvelope = try await channel.receive()
        guard case .pairingDecision(let decision) = decisionEnvelope.payload,
              decision.attemptID == attempt.id else {
            throw CoreError(code: .invalidInput)
        }
        if !decision.approved {
            try? reject(attempt.id)
            let rejected = try PairingAttempt(
                id: attempt.id,
                hostIdentity: attempt.hostIdentity,
                createdAt: attempt.createdAt,
                expiresAt: attempt.expiresAt,
                status: .rejected,
                codeDigest: attempt.codeDigest,
                clientIdentity: attempt.clientIdentity
            )
            try await channel.send(makeEnvelope(.pairingResponse(rejected), messageID: decisionEnvelope.messageID))
            return
        }

        guard await awaitRemotePairingApproval(attempt.id) else {
            let rejected = try PairingAttempt(
                id: attempt.id,
                hostIdentity: attempt.hostIdentity,
                createdAt: attempt.createdAt,
                expiresAt: attempt.expiresAt,
                status: .rejected,
                codeDigest: attempt.codeDigest,
                clientIdentity: attempt.clientIdentity
            )
            try await channel.send(makeEnvelope(.pairingResponse(rejected), messageID: decisionEnvelope.messageID))
            return
        }
        let approved = try PairingAttempt(
            id: attempt.id,
            hostIdentity: attempt.hostIdentity,
            createdAt: attempt.createdAt,
            expiresAt: attempt.expiresAt,
            status: .approved,
            codeDigest: attempt.codeDigest,
            clientIdentity: attempt.clientIdentity
        )
        try await channel.send(makeEnvelope(.pairingResponse(approved), messageID: decisionEnvelope.messageID))
        try await finishAuthentication(clientPublicKey: request.clientPublicKey, channel: channel)
    }

    private func handleReconnect(
        _ request: AuthenticationRequest,
        messageID: RequestID,
        channel: LocalNetworkChannel
    ) async throws {
        guard pairedIdentity(for: request.clientPublicKey) != nil else {
            throw CoreError(code: .deniedPermission)
        }
        try await finishAuthentication(
            clientPublicKey: request.clientPublicKey,
            sessionID: request.sessionID,
            messageID: messageID,
            channel: channel
        )
    }

    private func finishAuthentication(
        clientPublicKey: Data,
        sessionID: SessionID? = nil,
        messageID: RequestID? = nil,
        channel: LocalNetworkChannel
    ) async throws {
        let resolvedSessionID: SessionID
        if let sessionID {
            resolvedSessionID = sessionID
        } else {
            resolvedSessionID = try SessionID(rawValue: "session-\(UUID().uuidString.lowercased())")
        }
        let sessionID = resolvedSessionID
        let hostKey = KeyAgreementIdentity()
        let nonce = Data((0..<32).map { _ in UInt8.random(in: 0...255) })
        let challenge = try AuthenticationChallenge(
            sessionID: sessionID,
            nonce: nonce,
            hostPublicKey: hostKey.publicKeyData
        )
        try await channel.send(makeEnvelope(.authenticationChallenge(challenge), messageID: messageID))
        let responseEnvelope = try await channel.receive()
        guard case .authenticationResponse(let response) = responseEnvelope.payload,
              response.sessionID == sessionID else {
            throw CoreError(code: .invalidInput)
        }
        let cipher = try hostKey.cipher(with: clientPublicKey)
        guard try cipher.open(response.proof, associatedData: Self.authenticationAssociatedData) == nonce else {
            throw CoreError(code: .deniedPermission)
        }
        let acknowledgement = try AuthenticationResponse(sessionID: sessionID, proof: Data("ok".utf8))
        try await channel.send(makeEnvelope(.authenticationResponse(acknowledgement), messageID: responseEnvelope.messageID))
        let readyEnvelope = try await channel.receive()
        guard case .authenticationResponse(let ready) = readyEnvelope.payload,
              ready.sessionID == sessionID,
              ready.proof == Data("ready".utf8) else {
            throw CoreError(code: .invalidInput)
        }
        channel.upgrade(to: cipher)
        authenticate(sessionID: sessionID)
        guard let snapshot else { throw CoreError(code: .disconnectedHost, retryable: true) }
        try await channel.send(makeEnvelope(.snapshot(snapshot)))
        try await runSession(channel, sessionID: sessionID)
    }

    private func runSession(_ channel: LocalNetworkChannel, sessionID: SessionID) async throws {
        let deckSession = DeckHostSession(hub: deckHub, sessionID: sessionID, channel: channel, clock: clock)
        let calls = SessionCalls()
        do {
            try await serveSession(channel, deckSession: deckSession, calls: calls)
        } catch {
            calls.cancelAll()
            await deckSession.end()
            throw error
        }
        calls.cancelAll()
        await deckSession.end()
    }

    private func serveSession(_ channel: LocalNetworkChannel, deckSession: DeckHostSession, calls: SessionCalls) async throws {
        while true {
            let envelope = try await channel.receive()
            if await deckSession.handle(envelope) { continue }
            switch envelope.payload {
            case .snapshotRequest:
                guard let snapshot else { throw CoreError(code: .disconnectedHost, retryable: true) }
                try await channel.send(makeEnvelope(.snapshot(snapshot), messageID: envelope.messageID))
            case .actionRequest(let request):
                authenticate(sessionID: request.sessionID)
                if capabilityRegistry.hasAsyncAdapter(request.capabilityID) {
                    let messageID = envelope.messageID
                    calls.add { [weak self] in
                        await self?.answerAsync(request, messageID: messageID, on: channel)
                    }
                    continue
                }
                guard let result = dispatch(request) else {
                    throw CoreError(code: .disconnectedHost, retryable: true)
                }
                try await channel.send(makeEnvelope(.acknowledgement(result.acknowledgement), messageID: envelope.messageID))
                try await channel.send(makeEnvelope(.actionResult(result.result), messageID: envelope.messageID))
            case .revoke(let request):
                try await revoke(deviceID: request.deviceID)
                let acknowledgement = Acknowledgement(requestID: envelope.messageID, acceptedAt: clock.now())
                try await channel.send(makeEnvelope(.acknowledgement(acknowledgement), messageID: envelope.messageID))
                return
            default:
                throw CoreError(code: .invalidInput)
            }
        }
    }

    private func answerAsync(_ request: ActionRequest, messageID: RequestID, on channel: LocalNetworkChannel) async {
        guard let result = await dispatchAsync(request) else { return }
        guard let acknowledgement = try? makeEnvelope(.acknowledgement(result.acknowledgement), messageID: messageID),
              let outcome = try? makeEnvelope(.actionResult(result.result), messageID: messageID) else { return }
        try? await channel.send(acknowledgement)
        try? await channel.send(outcome)
    }

    private static let authenticationAssociatedData = Data("switchintosh-auth-v1".utf8)

    private func awaitRemotePairingApproval(_ attemptID: PairingAttemptID) async -> Bool {
        if let outcome = remoteApprovalOutcomes.removeValue(forKey: attemptID) {
            return outcome
        }
        return await withCheckedContinuation { continuation in
            remoteApprovalWaiters[attemptID] = continuation
        }
    }

    private func resolveRemoteApproval(_ attemptID: PairingAttemptID, approved: Bool) {
        if let continuation = remoteApprovalWaiters.removeValue(forKey: attemptID) {
            continuation.resume(returning: approved)
        } else {
            remoteApprovalOutcomes[attemptID] = approved
        }
    }

    func pairedIdentity(for publicKey: Data) -> DeviceIdentity? {
        pairedDevices.first { device in
            guard let storedKey = try? secretStore.read(account: SettingsStoreBridge.deviceAccount(device.identity.id)) else {
                return false
            }
            return storedKey == publicKey
        }?.identity
    }
    func authenticate(sessionID: SessionID) {
        actionRouter?.authenticate(sessionID: sessionID)
    }

    func dispatch(_ request: ActionRequest) -> ActionRouter.DispatchResult? {
        guard let result = actionRouter?.dispatch(request) else { return nil }
        refreshSnapshot()
        return result
    }

    func dispatchAsync(_ request: ActionRequest) async -> ActionRouter.DispatchResult? {
        refreshPermissionsIfBlocked(for: request.capabilityID)
        return await actionRouter?.dispatchAsync(request)
    }

    private func refreshPermissionsIfBlocked(for capabilityID: CapabilityID) {
        guard let before = capabilityRegistry.capability(capabilityID),
              before.availability == .permissionRequired,
              let permission = before.permissionID,
              permission == .accessibility || permission == .screenCapture else { return }
        capabilityRegistry.refreshSystemPermissions()
        if capabilityRegistry.capability(capabilityID)?.availability != before.availability {
            refreshSnapshot()
        }
    }
 
    var installedControlApps: [InstalledControlApp] {
        packageLifecycleManager.allInstalled()
    }
 
    func fetchCatalog(_ query: CatalogQuery) async throws -> CatalogResponse {
        guard let marketplaceCatalogClient else {
            throw CoreError(code: .unavailableCapability)
        }
        let response = try await marketplaceCatalogClient.fetchCatalog(query)
        catalogResponse = response
        return response
    }
 
    func installPackage(packageID: PackageID, version: PackageVersion) async throws -> InstalledControlApp {
        guard let packageArtifactClient else {
            throw CoreError(code: .unavailableCapability)
        }
        let artifact = try await packageArtifactClient.fetchArtifact(packageID: packageID, version: version)
        return try installPackage(artifact)
    }
 
    func installPackage(_ artifact: PackageArtifact) throws -> InstalledControlApp {
        let installed = try packageLifecycleManager.install(artifact)
        refreshSnapshot()
        return installed
    }
 
    func updatePackage(_ artifact: PackageArtifact) throws -> InstalledControlApp {
        let updated = try packageLifecycleManager.update(artifact)
        refreshSnapshot()
        return updated
    }
 
    func enablePackage(packageID: PackageID) throws -> InstalledControlApp {
        let enabled = try packageLifecycleManager.enable(packageID: packageID)
        refreshSnapshot()
        return enabled
    }
 
    func disablePackage(packageID: PackageID) throws -> InstalledControlApp {
        let disabled = try packageLifecycleManager.disable(packageID: packageID)
        refreshSnapshot()
        return disabled
    }
 
    func removePackage(packageID: PackageID) throws -> InstalledControlApp {
        let removed = try packageLifecycleManager.remove(packageID: packageID)
        refreshSnapshot()
        return removed
    }
 
    func quarantinePackage(packageID: PackageID) throws -> InstalledControlApp {
        let quarantined = try packageLifecycleManager.quarantine(packageID: packageID)
        refreshSnapshot()
        return quarantined
    }
 
    func revokePackage(packageID: PackageID) throws -> InstalledControlApp {
        let revoked = try packageLifecycleManager.revoke(packageID: packageID)
        _ = try settingsBridge.reset(.controlApp(try ControlAppID(packageID.rawValue)))
        refreshSnapshot()
        return revoked
    }
 
    func rollbackPackage(packageID: PackageID) throws -> InstalledControlApp {
        let rolledBack = try packageLifecycleManager.rollback(packageID: packageID)
        refreshSnapshot()
        return rolledBack
    }

    func resetF01Store() throws -> SettingsResetResult {
        let result = try settingsBridge.reset(.entireF01Store)
        try packageLifecycleManager.resetMarketplace()
        try pairingCoordinator.resetAll()
        for continuation in remoteApprovalWaiters.values {
            continuation.resume(returning: false)
        }
        remoteApprovalWaiters.removeAll()
        remoteApprovalOutcomes.removeAll()
        state = .unpaired
        pendingPairing = nil
        refreshSnapshot()
        return result
    }

    private func refreshSnapshot() {
        snapshot = try? StateSnapshot(
            connectionState: state,
            hostIdentity: hostIdentity,
            protocolVersion: .initial,
            capabilities: capabilityRegistry.allCapabilities(),
            permissions: capabilityRegistry.allPermissionGrants(),
            installedControlApps: packageLifecycleManager.allInstalled(),
            settingsVersion: 1,
            lastEventSequence: 0,
            defaultControlState: defaultControlAdapter.state
        )
    }
}

enum HostProcessIdentity {
    static let displayName = Host.current().localizedName ?? "This Mac"
    static let accountLabel = NSUserName()
}

@MainActor
private final class SessionCalls {
    private var tasks: [UUID: Task<Void, Never>] = [:]

    func add(_ operation: @escaping @MainActor () async -> Void) {
        let id = UUID()
        tasks[id] = Task { @MainActor [weak self] in
            await operation()
            self?.tasks.removeValue(forKey: id)
        }
    }

    func cancelAll() {
        for task in tasks.values { task.cancel() }
        tasks.removeAll()
    }
}
