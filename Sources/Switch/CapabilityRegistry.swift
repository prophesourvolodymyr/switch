import AppKit
import DeckHostKit
import Foundation
import SwitchinToshCore

@MainActor
final class CapabilityRegistry: ObservableObject {
    private(set) var capabilities: [CapabilityID: Capability]
    private var adapters: [CapabilityID: @Sendable (String, JSONValue) throws -> JSONValue] = [:]
    private var asyncAdapters: [CapabilityID: @Sendable (String, JSONValue) async throws -> JSONValue] = [:]
    private var permissionGrants: [PermissionID: PermissionGrantState] = [:]

    init() {
        capabilities = [:]
        registerDefaults()
    }

    func capability(_ id: CapabilityID) -> Capability? { capabilities[id] }

    func allCapabilities() -> [Capability] {
        capabilities.values.sorted { $0.id.rawValue < $1.id.rawValue }
    }

    func allPermissionGrants() -> [PermissionGrant] {
        permissionGrants
            .map { PermissionGrant(permissionID: $0.key, state: $0.value, grantedAt: $0.value == .granted ? .now : nil) }
            .sorted { $0.permissionID.rawValue < $1.permissionID.rawValue }
    }

    func setPermission(_ permissionID: PermissionID, state: PermissionGrantState) {
        permissionGrants[permissionID] = state
        refreshAvailability(for: permissionID)
    }

    func refreshSystemPermissions() {
        setPermission(.accessibility, state: AXIsProcessTrusted() ? .granted : .denied)
        setPermission(.screenCapture, state: CGPreflightScreenCaptureAccess() ? .granted : .denied)
    }

    func registerAdapter(
        for capabilityID: CapabilityID,
        makesAvailable: Bool = false,
        adapter: @escaping @Sendable (String, JSONValue) throws -> JSONValue
    ) {
        adapters[capabilityID] = adapter
        guard makesAvailable, let capability = capabilities[capabilityID] else { return }
        capabilities[capabilityID] = try? Capability(
            id: capability.id,
            title: capability.title,
            explanation: capability.explanation,
            risk: capability.risk,
            permissionID: capability.permissionID,
            supportedActions: capability.supportedActions,
            availability: .available
        )
    }

    func registerFixtureAdapter(
        for capabilityID: CapabilityID,
        adapter: @escaping @Sendable (String, JSONValue) throws -> JSONValue
    ) {
        registerAdapter(for: capabilityID, makesAvailable: true, adapter: adapter)
    }

    func performAction(capabilityID: CapabilityID, actionName: String, input: JSONValue) throws -> JSONValue {
        guard let adapter = adapters[capabilityID] else { throw CoreError(code: .unavailableCapability) }
        return try adapter(actionName, input)
    }

    func performFixtureAction(capabilityID: CapabilityID, actionName: String, input: JSONValue) throws -> JSONValue {
        try performAction(capabilityID: capabilityID, actionName: actionName, input: input)
    }

    func registerDeckFeature(
        _ info: HostFeatureInfo,
        perform: @escaping @Sendable (String, JSONValue) async throws -> JSONValue
    ) {
        let availability: CapabilityAvailability = {
            guard let permission = info.permission else { return .available }
            return permissionState(permission) == .granted ? .available : .permissionRequired
        }()
        guard let capability = try? info.makeCapability(availability: availability) else { return }
        capabilities[capability.id] = capability
        asyncAdapters[capability.id] = perform
        if let permission = info.permission, permissionGrants[permission] == nil {
            permissionGrants[permission] = .notRequested
        }
    }

    func hasAsyncAdapter(_ capabilityID: CapabilityID) -> Bool {
        asyncAdapters[capabilityID] != nil
    }

    func performActionAsync(capabilityID: CapabilityID, actionName: String, input: JSONValue) async throws -> JSONValue {
        if let adapter = asyncAdapters[capabilityID] {
            return try await adapter(actionName, input)
        }
        return try performAction(capabilityID: capabilityID, actionName: actionName, input: input)
    }

    func permissionState(_ permissionID: PermissionID) -> PermissionGrantState {
        permissionGrants[permissionID] ?? .notRequested
    }

    private func refreshAvailability(for permissionID: PermissionID) {
        for (id, capability) in capabilities where capability.permissionID == permissionID {
            let availability: CapabilityAvailability = permissionState(permissionID) == .granted ? .available : .permissionRequired
            capabilities[id] = try? Capability(
                id: capability.id,
                title: capability.title,
                explanation: capability.explanation,
                risk: capability.risk,
                permissionID: capability.permissionID,
                supportedActions: capability.supportedActions,
                availability: availability
            )
        }
    }

    private func registerDefaults() {
        let definitions: [(CapabilityID, String, String, CapabilityRisk, PermissionID?, [String], CapabilityAvailability)] = [
            (.windows, "Windows", "Inspect and focus approved Mac windows.", .high, .accessibility, ["focus", "close", "hide", DefaultControlActionName.focusWindow.rawValue, DefaultControlActionName.activateBrowserTab.rawValue], .permissionRequired),
            (.apps, "Apps", "Launch and focus approved Mac apps.", .medium, .accessibility, ["launch", "focus", DefaultControlActionName.activateApp.rawValue], .permissionRequired),
            (.workspaces, "Workspaces", "Switch between Mac workspaces.", .medium, .accessibility, ["next", "previous", DefaultControlActionName.nextWorkspace.rawValue, DefaultControlActionName.previousWorkspace.rawValue], .permissionRequired),
            (.media, "Media", "Control supported media sessions.", .low, nil, ["playPause", "next", "previous", DefaultControlActionName.playPause.rawValue, DefaultControlActionName.previousTrack.rawValue, DefaultControlActionName.nextTrack.rawValue, DefaultControlActionName.adjustPlayer.rawValue], .unsupported),
            (.websites, "Websites", "Open approved websites.", .medium, nil, ["open"], .unsupported),
            (.terminalSessions, "Terminal sessions", "Connect to approved terminal sessions.", .sensitive, .terminal, ["list", "focus"], .unsupported),
            (.aiSessions, "AI sessions", "Connect to approved AI sessions.", .sensitive, .terminal, ["list", "focus"], .unsupported),
            (.installedControlApps, "Installed control apps", "Inspect installed control-app metadata.", .low, nil, ["list"], .available)
        ]
        for definition in definitions {
            capabilities[definition.0] = try? Capability(
                id: definition.0,
                title: definition.1,
                explanation: definition.2,
                risk: definition.3,
                permissionID: definition.4,
                supportedActions: definition.5,
                availability: definition.6
            )
        }
        permissionGrants[.accessibility] = .notRequested
        permissionGrants[.screenCapture] = .notRequested
        permissionGrants[.terminal] = .notRequested
    }
}
