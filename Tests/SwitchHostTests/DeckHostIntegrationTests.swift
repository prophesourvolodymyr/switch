import XCTest
import DeckHostKit
import SwitchinToshCore
@testable import SwitchinTosh

@MainActor
final class DeckHostIntegrationTests: XCTestCase {
    private let clock = FixedClock(Timestamp(millisecondsSince1970: 1_700_000_000_000))

    func testDeckActionIsDeniedUntilItsPermissionIsGrantedThenRunsThroughTheHub() async throws {
        let feature = FakeDeckFeature(permission: .terminal)
        let service = try await pairedService(feature: feature)
        let capabilityID = try DeckTopic.capabilityID(forFeature: "fake")
        XCTAssertEqual(service.capabilityRegistry.capability(capabilityID)?.availability, .permissionRequired)

        let denied = try await XCTUnwrapAsync(await service.dispatchAsync(try request("req-denied", capabilityID: capabilityID)))
        guard case .failure(let error) = denied.result.outcome else { return XCTFail("expected a failure") }
        XCTAssertEqual(error.code, .deniedPermission)
        XCTAssertEqual(feature.performCount, 0)

        service.capabilityRegistry.setPermission(.terminal, state: .granted)
        let allowed = try await XCTUnwrapAsync(await service.dispatchAsync(try request("req-allowed", capabilityID: capabilityID)))
        guard case .success(let value) = allowed.result.outcome else { return XCTFail("expected a success") }
        XCTAssertEqual(value["echo"]?["n"], 1)
        XCTAssertEqual(feature.performCount, 1)
    }

    func testConcurrentDuplicateRequestRunsOnceAndIsFlaggedAsDuplicate() async throws {
        let feature = FakeDeckFeature(permission: nil)
        feature.delayNanoseconds = 80_000_000
        let service = try await pairedService(feature: feature)
        let capabilityID = try DeckTopic.capabilityID(forFeature: "fake")
        let call = try request("req-once", capabilityID: capabilityID)

        async let first = service.dispatchAsync(call)
        async let second = service.dispatchAsync(call)
        let results = await [first, second].compactMap { $0 }

        XCTAssertEqual(results.count, 2)
        XCTAssertEqual(feature.performCount, 1)
        XCTAssertEqual(results.filter { $0.acknowledgement.duplicate }.count, 1)
        for result in results {
            guard case .success = result.result.outcome else { return XCTFail("expected a success") }
        }
    }

    func testExpiredDeckRequestNeverReachesTheFeature() async throws {
        let feature = FakeDeckFeature(permission: nil)
        let service = try await pairedService(feature: feature)
        let capabilityID = try DeckTopic.capabilityID(forFeature: "fake")
        let stale = try ActionRequest(
            requestID: RequestID("req-stale"),
            sessionID: SessionID("session-deck-test"),
            capabilityID: capabilityID,
            actionName: "ping",
            input: .object(["n": .number(1)]),
            issuedAt: clock.now().adding(milliseconds: -20_000),
            expiresAt: clock.now().adding(milliseconds: -10_000)
        )

        let result = try await XCTUnwrapAsync(await service.dispatchAsync(stale))
        guard case .failure(let error) = result.result.outcome else { return XCTFail("expected a failure") }
        XCTAssertEqual(error.code, .staleRequest)
        XCTAssertEqual(feature.performCount, 0)
    }

    func testSessionThatNeverAuthenticatedIsRejected() async throws {
        let feature = FakeDeckFeature(permission: nil)
        let service = try await pairedService(feature: feature, authenticate: false)
        let capabilityID = try DeckTopic.capabilityID(forFeature: "fake")

        let result = try await XCTUnwrapAsync(await service.dispatchAsync(try request("req-anon", capabilityID: capabilityID)))
        guard case .failure(let error) = result.result.outcome else { return XCTFail("expected a failure") }
        XCTAssertEqual(error.code, .disconnectedHost)
        XCTAssertEqual(feature.performCount, 0)
    }

    private func request(_ id: String, capabilityID: CapabilityID) throws -> ActionRequest {
        try ActionRequest(
            requestID: RequestID(id),
            sessionID: SessionID("session-deck-test"),
            capabilityID: capabilityID,
            actionName: "ping",
            input: .object(["n": .number(1)]),
            issuedAt: clock.now(),
            expiresAt: clock.now().adding(milliseconds: 10_000)
        )
    }

    func testTerminalControlSwitchGrantsThePermissionAndSurvivesARestart() throws {
        let defaults = UserDefaults(suiteName: "deck-terminal-\(UUID().uuidString)")!
        let feature = FakeDeckFeature(permission: .terminal)
        let capabilityID = try DeckTopic.capabilityID(forFeature: "fake")

        let first = makeService(feature: feature, defaults: defaults)
        XCTAssertFalse(first.terminalControlEnabled)
        XCTAssertEqual(first.capabilityRegistry.capability(capabilityID)?.availability, .permissionRequired)

        first.setTerminalControl(true)
        XCTAssertEqual(first.capabilityRegistry.capability(capabilityID)?.availability, .available)

        let second = makeService(feature: feature, defaults: defaults)
        XCTAssertTrue(second.terminalControlEnabled)
        XCTAssertEqual(second.capabilityRegistry.capability(capabilityID)?.availability, .available)

        second.setTerminalControl(false)
        XCTAssertEqual(second.capabilityRegistry.capability(capabilityID)?.availability, .permissionRequired)
    }

    private func makeService(feature: FakeDeckFeature, defaults: UserDefaults = UserDefaults(suiteName: "deck-tests-\(UUID().uuidString)")!) -> ControlHostService {
        let secrets = InMemorySecretStore()
        return ControlHostService(
            secretStore: secrets,
            settingsBridge: SettingsStoreBridge(store: InMemoryVersionedSettingsStore(), secrets: secrets),
            clock: clock,
            deckFeatures: [feature],
            defaults: defaults
        )
    }

    private func pairedService(feature: FakeDeckFeature, authenticate: Bool = true) async throws -> ControlHostService {
        let service = makeService(feature: feature)
        let display = service.beginPairing()
        let key = KeyAgreementIdentity()
        let client = try DeviceIdentity(id: try DeviceID("iphone-deck-test"), role: .remote, displayName: "Test iPhone", protocolRange: .initial, createdAt: display.attempt.createdAt)
        _ = try service.receivePairing(try PairingRequest(attemptID: display.attempt.id, hostID: .switchinTosh, clientIdentity: client, code: display.shortCode, clientPublicKey: key.publicKeyData))
        _ = try await service.approve(display.attempt.id)
        XCTAssertEqual(service.state, .connected)
        if authenticate { service.authenticate(sessionID: try SessionID("session-deck-test")) }
        return service
    }
}

@MainActor
private final class FakeDeckFeature: HostFeature {
    let info: HostFeatureInfo
    var delayNanoseconds: UInt64 = 0
    private(set) var performCount = 0

    init(permission: PermissionID?) {
        info = HostFeatureInfo(id: "fake", title: "Fake", explanation: "Test feature", permission: permission, actions: ["ping"])
    }

    func perform(action: String, input: JSONValue) async throws -> JSONValue {
        performCount += 1
        if delayNanoseconds > 0 { try await Task.sleep(nanoseconds: delayNanoseconds) }
        return .object(["echo": input])
    }
}

private func XCTUnwrapAsync<T>(_ value: @autoclosure () async throws -> T?, file: StaticString = #filePath, line: UInt = #line) async throws -> T {
    guard let unwrapped = try await value() else {
        XCTFail("expected a value", file: file, line: line)
        throw CoreError(code: .internalFailure)
    }
    return unwrapped
}

@MainActor
final class WakeHostFeatureTests: XCTestCase {
    func testInfoListsAtMostFourInterfacesWithTheirAddresses() async throws {
        let interfaces = (0..<6).map { WakeInterface(name: "en\($0)", mac: "aa:bb:cc:dd:ee:0\($0)", broadcast: "192.168.\($0).255") }
        let feature = WakeHostFeature(interfaces: { interfaces })

        let answer = try await feature.perform(action: "info", input: .null)

        let entries = try XCTUnwrap(answer["interfaces"]?.arrayValue)
        XCTAssertEqual(entries.count, 4)
        XCTAssertEqual(entries[0]["mac"]?.stringValue, "aa:bb:cc:dd:ee:00")
        XCTAssertEqual(entries[0]["broadcast"]?.stringValue, "192.168.0.255")
    }

    func testAnyOtherActionIsRejected() async {
        let feature = WakeHostFeature(interfaces: { [] })
        do {
            _ = try await feature.perform(action: "reboot", input: .null)
            XCTFail("expected a rejection")
        } catch {
            XCTAssertEqual((error as? CoreError)?.code, .invalidInput)
        }
    }

    func testHostRegistersTheWakeCapabilityByDefault() {
        let secrets = InMemorySecretStore()
        let service = ControlHostService(
            secretStore: secrets,
            settingsBridge: SettingsStoreBridge(store: InMemoryVersionedSettingsStore(), secrets: secrets),
            clock: FixedClock(Timestamp(millisecondsSince1970: 1_700_000_000_000)),
            defaults: UserDefaults(suiteName: "wake-host-\(UUID().uuidString)")!
        )
        XCTAssertNotNil(service.capabilityRegistry.capability(try! DeckTopic.capabilityID(forFeature: "wake")))
    }
}
