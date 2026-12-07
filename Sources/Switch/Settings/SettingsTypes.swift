import SwiftUI

enum SettingsPage: Hashable, Identifiable {
    case general
    case picker
    case windows
    case shortcuts
    case appearance
    case iphone
    case permissions
    case about
    case marketplace

    var id: String {
        switch self {
        case .general: "general"
        case .picker: "picker"
        case .windows: "windows"
        case .shortcuts: "shortcuts"
        case .appearance: "appearance"
        case .iphone: "iphone"
        case .permissions: "permissions"
        case .about: "about"
        case .marketplace: "marketplace"
        }
    }

    var title: String {
        switch self {
        case .general: "General"
        case .picker: "Picker"
        case .windows: "Saved windows"
        case .shortcuts: "Shortcuts"
        case .appearance: "Appearance"
        case .iphone: "Connect iPhone"
        case .permissions: "Permissions"
        case .about: "About"
        case .marketplace: "Marketplace"
        }
    }

    var subtitle: String {
        switch self {
        case .general: "Startup, the menu bar, and how SwitchinTosh runs."
        case .picker: "How the window switcher orders, filters, and responds."
        case .windows: "Names you type in the picker to jump to a window, tab or project, or to open it when it is closed."
        case .shortcuts: "The hotkeys that open the picker. Hold, tap, or make it stick."
        case .appearance: "Theme, accent, glass, and the size of the picker."
        case .iphone: "Pair your iPhone and choose what it can control on this Mac."
        case .permissions: "What macOS lets SwitchinTosh see and do."
        case .about: "Version, license, and credits."
        case .marketplace: "Control apps for your iPhone remote."
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .picker: "rectangle.on.rectangle"
        case .windows: "bookmark.fill"
        case .shortcuts: "command"
        case .appearance: "circle.lefthalf.filled"
        case .iphone: "iphone"
        case .permissions: "lock.shield"
        case .about: "info.circle"
        case .marketplace: "storefront"
        }
    }

    var family: ToshIconFamily {
        switch self {
        case .general: .graphite
        case .picker: .blue
        case .windows: .rose
        case .shortcuts: .indigo
        case .appearance: .violet
        case .iphone: .teal
        case .permissions: .amber
        case .about: .graphite
        case .marketplace: .green
        }
    }

    var accent: Color {
        family == .graphite ? ToshIconFamily.blue.color : family.color
    }
}
