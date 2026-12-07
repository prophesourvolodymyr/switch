import Foundation

struct PickerTab: Identifiable, Equatable {
    enum Source: Equatable {
        case browser(BrowserTab)
        case app(tab: AppTab, window: WindowInfo)
    }

    let id: String
    let title: String
    let detail: String?
    let appName: String
    let bundleID: String?
    let pid: pid_t
    let isCurrent: Bool
    let symbol: String
    let source: Source

    init(browser tab: BrowserTab) {
        id = "browser:" + tab.id
        title = tab.title
        detail = tab.url
        appName = tab.browserName
        bundleID = tab.bundleID
        pid = 0
        isCurrent = tab.isActive
        symbol = "globe"
        source = .browser(tab)
    }

    init(app tab: AppTab, window: WindowInfo) {
        id = "app:\(window.id):" + tab.id
        title = tab.title
        detail = tab.detail
        appName = window.appName
        bundleID = window.bundleID
        pid = window.pid
        isCurrent = tab.isSelected
        symbol = Self.terminalBundles.contains(window.bundleID ?? "") ? "terminal" : "rectangle.topthird.inset.filled"
        source = .app(tab: tab, window: window)
    }

    var imageKey: String {
        switch source {
        case .browser(let tab):
            TabImageCache.key(bundleID: tab.bundleID, pid: 0, tab: tab.stableKey)
        case .app(let tab, let window):
            TabImageCache.key(bundleID: window.bundleID, pid: window.pid, tab: tab.stableKey)
        }
    }

    var isPinned: Bool {
        if case .browser(let tab) = source { return tab.isPinned }
        return false
    }

    private static let terminalBundles: Set<String> = [
        "com.mitchellh.ghostty",
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "com.github.wez.wezterm",
        "net.kovidgoyal.kitty",
        "org.alacritty",
    ]
}
