import CoreGraphics
import Foundation

struct SettingsSidebarLayout: Equatable {
    static let defaultWidth: CGFloat = 238
    static let minimumWidth: CGFloat = 200
    static let maximumWidth: CGFloat = 380
    static let snapThreshold: CGFloat = 150
    static let keyboardStep: CGFloat = 16
    static let minimumContentWidth: CGFloat = 560
    static let visibleKey = "com.tosh.switchintosh.settings.sidebar.visible"
    static let widthKey = "com.tosh.switchintosh.settings.sidebar.width"

    private(set) var width: CGFloat
    private(set) var isVisible: Bool

    init(width: CGFloat = SettingsSidebarLayout.defaultWidth, isVisible: Bool = true) {
        self.width = Self.clamped(width)
        self.isVisible = isVisible
    }

    init(defaults: UserDefaults) {
        let storedWidth = defaults.object(forKey: Self.widthKey) as? Double
        let storedVisible = defaults.object(forKey: Self.visibleKey) as? Bool
        self.init(width: storedWidth.map { CGFloat($0) } ?? Self.defaultWidth, isVisible: storedVisible ?? true)
    }

    static func clamped(_ width: CGFloat) -> CGFloat {
        guard width.isFinite else { return defaultWidth }
        return min(max(width, minimumWidth), maximumWidth)
    }

    static func limit(availableWidth: CGFloat, inset: CGFloat) -> CGFloat {
        min(maximumWidth, max(minimumWidth, availableWidth - minimumContentWidth - inset * 2))
    }

    static func wouldClose(startWidth: CGFloat, translation: CGFloat) -> Bool {
        startWidth + translation < snapThreshold
    }

    static func liveWidth(startWidth: CGFloat, translation: CGFloat) -> CGFloat {
        clamped(startWidth + translation)
    }

    func save(to defaults: UserDefaults) {
        defaults.set(Double(width), forKey: Self.widthKey)
        defaults.set(isVisible, forKey: Self.visibleKey)
    }

    func effectiveWidth(availableWidth: CGFloat, inset: CGFloat) -> CGFloat {
        min(width, Self.limit(availableWidth: availableWidth, inset: inset))
    }

    func occupiedWidth(availableWidth: CGFloat, inset: CGFloat) -> CGFloat {
        isVisible ? effectiveWidth(availableWidth: availableWidth, inset: inset) + inset * 2 : 0
    }

    mutating func toggle() {
        isVisible.toggle()
    }

    mutating func resetWidth() {
        width = Self.defaultWidth
    }

    mutating func adjust(by delta: CGFloat) {
        width = Self.clamped(width + delta)
    }

    mutating func endDrag(startWidth: CGFloat, translation: CGFloat) {
        if Self.wouldClose(startWidth: startWidth, translation: translation) {
            width = Self.clamped(startWidth)
            isVisible = false
        } else {
            width = Self.liveWidth(startWidth: startWidth, translation: translation)
        }
    }
}
