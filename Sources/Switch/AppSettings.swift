public enum AppSettingControlKind: Hashable {
    case toggle
    case choice(options: [String])
    case slider(minimum: Double, maximum: Double, step: Double)
    case action
    case navigation(destination: String)
}

public struct AppSettingItem: Identifiable, Hashable {
    public let id: String
    public let symbol: String
    public let title: String
    public let value: String
    public let control: AppSettingControlKind
    public let previewAction: String?
}

public struct AppSettingsSection: Identifiable, Hashable {
    public let id: String
    public let title: String
    public let items: [AppSettingItem]
}

public struct AppSettingsBlueprint: Identifiable, Hashable {
    public let id: String
    public let version: String
    public let sections: [AppSettingsSection]
}
