import Foundation

enum PickerStyle: String, CaseIterable, Identifiable {
    case capture
    case headless

    var id: String { rawValue }

    var label: String {
        switch self {
        case .capture: "Screen capture"
        case .headless: "Headless"
        }
    }

    var detail: String {
        switch self {
        case .capture: "Live window previews. Needs Screen Recording."
        case .headless: "One big icon with its title and traffic lights. No screen capture, no extra permission."
        }
    }
}

enum LayoutStyle: String, CaseIterable, Identifiable {
    case bento
    case grid

    var id: String { rawValue }

    var label: String {
        switch self {
        case .bento: "Bento"
        case .grid: "Grid"
        }
    }

    var detail: String {
        switch self {
        case .bento: "Bigger windows and work apps get bigger cards. Small pop-ups stay small."
        case .grid: "Every card the same size in even columns."
        }
    }
}

enum WidgetCorner: String, CaseIterable, Identifiable {
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight

    var id: String { rawValue }

    var label: String {
        switch self {
        case .topLeft: "Top left"
        case .topRight: "Top right"
        case .bottomLeft: "Bottom left"
        case .bottomRight: "Bottom right"
        }
    }

    var isLeft: Bool { self == .topLeft || self == .bottomLeft }
    var isTop: Bool { self == .topLeft || self == .topRight }
}

extension SwitchPreferences {
    var capturesWindows: Bool {
        showThumbnails && pickerStyle == .capture
    }

    var listLayout: Bool {
        verticalList || widgetMode
    }

    nonisolated static var storedCapturesWindows: Bool {
        storedShowThumbnails && UserDefaults.standard.string(forKey: pickerStyleKey) != PickerStyle.headless.rawValue
    }
}
