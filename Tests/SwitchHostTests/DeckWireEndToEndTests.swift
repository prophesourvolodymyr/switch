import XCTest
import DeckHostKit
import SwitchinToshCore
@testable import SwitchinTosh

@MainActor
final class DeckWireEndToEndTests: XCTestCase {
    func testTheRealPhoneClientPairsWithTheRealHostAndUsesTheDeckOverTheRealChannel() async throws {
        let clock = SystemClock()
        let hostIdentity = try DeviceIdentity(
            id: try DeviceID("com.tosh.switchintosh.e2e-\(UUID().uuidString.prefix(8).lowercased())"),
            role: .host,
            displayName: "E2E Mac",
            accountLabel: "e2e",
            protocolRange: .initial,
            createdAt: clock.now()
        )
        let feature = EchoFeature()
        let hostSecrets = InMemorySecretStore()
        let service = ControlHostService(
            secretStore: hostSecrets,
            settingsBridge: SettingsStoreBridge(store: InMemoryVersionedSettingsStore(), secrets: hostSecrets),
            clock: clock,
            hostIdentity: hostIdentity,
            deckFeatures: [feature],
            defaults: UserDefaults(suiteName: "deck-e2e-\(UUID().uuidString)")!
        )
        service.start()
        defer { service.stop() }
        try await Task.sleep(nanoseconds: 1_500_000_000)

        let display = service.beginPairing()
        let phone = try DeviceIdentity(
            id: try DeviceID("iphone-e2e-\(UUID().uuidString.prefix(8).lowercased())"),
            role: .remote,
            displayName: "E2E iPhone",
            protocolRange: .initial,
            createdAt: clock.now()
        )
        let client = LocalNetworkPairingClient(secrets: InMemorySecretStore(), clock: clock)
        let discovered = DiscoveredHost(
            identity: hostIdentity,
            protocolRange: .initial,
            packageFormat: ProtocolConstants.packageFormat,
            pairingAvailable: true
        )

        let attempt = try await step("submit pairing code") { try await withTimeout(15) { try await client.submitPairingCode(display.shortCode, for: discovered, clientIdentity: phone) } }
        let confirmation = Task { @MainActor in try await self.withTimeout(15) { try await client.confirmPairing(attempt.id) } }
        _ = try await step("host approve") { try await service.approve(attempt.id) }
        let snapshot = try await step("confirm pairing") { try await confirmation.value }
        let capabilityID = try DeckTopic.capabilityID(forFeature: "echo")
        XCTAssertTrue(snapshot.capabilities.contains { $0.id == capabilityID })

        var received: [DeckEvent] = []
        let collector = Task { @MainActor in
            for await event in await client.deckEvents() { received.append(event) }
        }
        defer { collector.cancel() }

        try await step("subscribe") { try await client.deckSetSubscriptions(["echo.state"]) }
        let activated = await eventually { feature.isActive }
        XCTAssertTrue(activated, "subscribing must activate the host feature")
        let first = await eventually { received.contains { $0.topic == "echo.state" } }
        XCTAssertTrue(first, "the activation event must reach the phone")

        let reply = try await step("ping call") { try await withTimeout(10) { try await client.deckCall(capability: capabilityID, action: "ping", input: .object(["n": .number(7)])) } }
        XCTAssertEqual(reply["echo"]?["n"], 7)

        _ = try await step("blob call") { try await withTimeout(10) { try await client.deckCall(capability: capabilityID, action: "blob", input: .null) } }
        let big = await eventually { received.contains { ($0.payload["blob"]?.stringValue?.count ?? 0) == 150_000 } }
        XCTAssertTrue(big, "a 150 KB event must cross the encrypted channel intact")

        client.deckSend(topic: "echo.input", payload: .object(["x": .number(1)]))
        let gotInput = await eventually { feature.inputs.count == 1 }
        XCTAssertTrue(gotInput, "fire-and-forget input must reach the host feature")

        do {
            _ = try await withTimeout(10) {
                try await client.deckCall(capability: capabilityID, action: "nope", input: .null)
            }
            XCTFail("an unsupported action must fail")
        } catch {
            XCTAssertNotNil(error as? CoreError)
        }

        await client.disconnect()
        let deactivated = await eventually { !feature.isActive }
        XCTAssertTrue(deactivated, "dropping the link must deactivate the host feature")
        XCTAssertEqual(feature.activations, 1)
    }

    private func step<T>(_ name: String, _ body: () async throws -> T) async throws -> T {
        do {
            return try await body()
        } catch {
            XCTFail("step \(name) failed: \(error)")
            throw error
        }
    }

    private func eventually(timeout: TimeInterval = 8, _ condition: @MainActor () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return condition()
    }

    private func withTimeout<T: Sendable>(_ seconds: TimeInterval, _ operation: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw CoreError(code: .disconnectedHost, retryable: true)
            }
            let value = try await group.next()!
            group.cancelAll()
            return value
        }
    }
}

@MainActor
private final class EchoFeature: HostFeature {
    let info = HostFeatureInfo(id: "echo", title: "Echo", explanation: "End to end test feature", permission: nil, actions: ["ping", "blob"])
    private(set) var isActive = false
    private(set) var activations = 0
    private(set) var inputs: [JSONValue] = []
    private weak var hub: DeckHostHub?

    func activate(hub: DeckHostHub) async {
        isActive = true
        activations += 1
        self.hub = hub
        hub.publish(topic: "echo.state", payload: .object(["ready": .bool(true)]))
    }

    func deactivate() async {
        isActive = false
    }

    func perform(action: String, input: JSONValue) async throws -> JSONValue {
        switch action {
        case "ping":
            return .object(["echo": input])
        case "blob":
            hub?.publish(topic: "echo.state", payload: .object(["blob": .string(String(repeating: "A", count: 150_000))]))
            return .object(["ok": .bool(true)])
        default:
            throw CoreError(code: .invalidInput)
        }
    }

    func handleInput(_ payload: JSONValue) async {
        inputs.append(payload)
    }
}
