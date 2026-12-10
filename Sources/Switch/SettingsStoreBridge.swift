import AppKit
import ServiceManagement
import SwitchinToshCore

@MainActor
final class SettingsStoreBridge {
    let store: VersionedSettingsStore
    let secrets: SecretStore

    init(
        store: VersionedSettingsStore? = nil,
        secrets: SecretStore = KeychainSecretStore()
    ) {
        self.secrets = secrets
        if let store {
            self.store = store
        } else {
            let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("SwitchinTosh", isDirectory: true)
                .appendingPathComponent("F01", isDirectory: true)
            self.store = JSONFileSettingsStore(directoryURL: directory) { [secrets] scope in
                switch scope {
                case .pairedDevice(let deviceID): try secrets.delete(account: Self.deviceAccount(deviceID))
                case .entireF01Store:
                    for account in ["session", "host-key", PairedDeviceRoster.account] { try secrets.delete(account: account) }
                case .controlApp, .allControlApps: break
                }
            }
        }
    }

    func hostSettings(permissionModel: PermissionStatusModel? = nil) -> HostSettings {
        let launchAtLogin: Bool
        if #available(macOS 13.0, *) {
            launchAtLogin = SMAppService.mainApp.status == .enabled
        } else {
            launchAtLogin = false
        }
        let stored = storedHostSettings()
        return (try? HostSettings(
            launchAtLogin: launchAtLogin,
            localDiscoveryEnabled: stored?.localDiscoveryEnabled ?? true,
            connectionPolicy: stored?.connectionPolicy ?? .localOnly,
            accessibilityGranted: permissionModel?.accessibility ?? AXIsProcessTrusted(),
            screenCaptureGranted: permissionModel?.screenCapture ?? CGPreflightScreenCaptureAccess(),
            defaultControl: stored?.defaultControl ?? .defaults
        )) ?? .defaults
    }

    func remoteSettings() -> RemoteSettings { .defaults }

    func storedDefaultControlSettings() -> DefaultControlSettings? {
        guard let settings = storedHostSettings(),
              settings.defaultControl.schemaVersion == DefaultControlSettings.currentSchemaVersion else {
            return nil
        }
        return settings.defaultControl
    }

    func defaultControlSettings() -> DefaultControlSettings {
        storedDefaultControlSettings() ?? .defaults
    }

    func writeDefaultControlSettings(_ settings: DefaultControlSettings) throws {
        let host = hostSettings()
        let updated = try HostSettings(
            schemaVersion: HostSettings.currentSchemaVersion,
            launchAtLogin: host.launchAtLogin,
            localDiscoveryEnabled: host.localDiscoveryEnabled,
            connectionPolicy: host.connectionPolicy,
            accessibilityGranted: host.accessibilityGranted,
            screenCaptureGranted: host.screenCaptureGranted,
            defaultControl: settings
        )
        let values = try CanonicalJSONDecoder().decode(JSONValue.self, from: canonicalBytes(updated))
        try store.write(try SettingsDocument(
            namespace: .host,
            schemaVersion: HostSettings.currentSchemaVersion,
            values: values
        ))
    }

    private func storedHostSettings() -> HostSettings? {
        guard let document = try? store.read(namespace: .host),
              document.schemaVersion <= HostSettings.currentSchemaVersion else {
            return nil
        }
        return try? CanonicalJSONDecoder().decode(HostSettings.self, from: canonicalBytes(document.values))
    }

    func hostDocument(permissionModel: PermissionStatusModel? = nil) -> SettingsDocument {
        let settings = hostSettings(permissionModel: permissionModel)
        let values = (try? CanonicalJSONDecoder().decode(JSONValue.self, from: canonicalBytes(settings))) ?? .object([:])
        return (try? SettingsDocument(namespace: .host, schemaVersion: HostSettings.currentSchemaVersion, values: values))
            ?? (try! SettingsDocument(namespace: .host, schemaVersion: 1, values: .object([:])))
    }

    func writeHostDocument(permissionModel: PermissionStatusModel? = nil) {
        try? store.write(hostDocument(permissionModel: permissionModel))
    }

    func readDocument(namespace: SettingsNamespace) -> SettingsDocument? {
        try? store.read(namespace: namespace)
    }

    func writeDocument(_ document: SettingsDocument) throws {
        try store.write(document)
    }

    func migrateDocument(_ document: SettingsDocument, to schemaVersion: Int) throws -> SettingsDocument {
        try store.migrate(document, to: schemaVersion)
    }

    func reset(_ scope: SettingsResetScope) throws -> SettingsResetResult {
        let result = try store.reset(scope)
        switch scope {
        case .pairedDevice(let deviceID):
            try deleteDeviceSecrets(deviceID)
        case .entireF01Store:
            for account in ["session", "host-key", PairedDeviceRoster.account] {
                try secrets.delete(account: account)
            }
        case .controlApp, .allControlApps:
            break
        }
        return result
    }

    func deleteDeviceSecrets(_ deviceID: DeviceID) throws {
        try secrets.delete(account: Self.deviceAccount(deviceID))
        try secrets.delete(account: Self.sessionAccount(deviceID))
    }

    nonisolated static func deviceAccount(_ deviceID: DeviceID) -> String { "device.\(deviceID.rawValue)" }
    nonisolated static func sessionAccount(_ deviceID: DeviceID) -> String { "session.\(deviceID.rawValue)" }
}
