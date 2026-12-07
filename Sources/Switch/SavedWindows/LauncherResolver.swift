import CoreGraphics
import Foundation

struct LauncherContext {
    var windows: [WindowInfo]
    var browserTabs: [BrowserTab]
    var rank: [String: UInt64] = [:]
    var tabIndex: [CGWindowID: [AppTab]] = [:]
}

enum LauncherAction: Equatable {
    case focusWindow(WindowInfo)
    case focusAppTab(AppTab, WindowInfo)
    case focusTab(BrowserTab)
    case open(SavedWindow)
}

struct LauncherHit: Equatable {
    let saved: SavedWindow
    let name: String
    let action: LauncherAction

    var verb: String {
        if case .open = action { return "Open" }
        return "Focus"
    }

    var target: String {
        switch action {
        case .focusWindow(let window): return window.title.isEmpty ? window.appName : window.title
        case .focusAppTab(let tab, _): return tab.title
        case .focusTab(let tab): return tab.title
        case .open(let saved): return saved.kind == .app ? saved.appName : saved.summary
        }
    }
}

enum LauncherResolver {
    nonisolated static func hit(_ saved: SavedWindow, name: String, context: LauncherContext) -> LauncherHit {
        LauncherHit(saved: saved, name: name, action: action(for: saved, context: context))
    }

    nonisolated static func action(for saved: SavedWindow, context: LauncherContext) -> LauncherAction {
        switch saved.kind {
        case .website:
            if let tab = liveTab(for: saved, in: context.browserTabs, rank: context.rank) { return .focusTab(tab) }
        case .app, .project:
            if let window = liveWindow(for: saved, in: context.windows) { return .focusWindow(window) }
            if let found = liveAppTab(for: saved, windows: context.windows, tabIndex: context.tabIndex) {
                return .focusAppTab(found.tab, found.window)
            }
        }
        return .open(saved)
    }

    nonisolated static func liveTab(for saved: SavedWindow, in tabs: [BrowserTab], rank: [String: UInt64]) -> BrowserTab? {
        guard let url = saved.url else { return nil }
        let matching = tabs.filter {
            $0.bundleID == saved.bundleID && SiteURL.matches(saved: url, candidate: $0.url, mode: saved.siteMatch)
        }
        return TabOrdering(pinned: .last, rank: rank).arrange(matching).first
    }

    nonisolated static func liveWindow(for saved: SavedWindow, in windows: [WindowInfo]) -> WindowInfo? {
        let candidates = windows.filter { $0.bundleID == saved.bundleID }
        guard !candidates.isEmpty else { return nil }
        if let needle = needle(for: saved) {
            return candidates.first { !$0.isWindowless && titleContains($0.title, needle) }
        }
        guard saved.kind == .app else { return nil }
        return candidates.first { !$0.isWindowless } ?? candidates.first
    }

    nonisolated static func liveAppTab(
        for saved: SavedWindow,
        windows: [WindowInfo],
        tabIndex: [CGWindowID: [AppTab]]
    ) -> (tab: AppTab, window: WindowInfo)? {
        guard saved.kind == .project, let needle = needle(for: saved) else { return nil }
        for window in windows where window.bundleID == saved.bundleID && !window.isWindowless {
            if let tab = tabIndex[window.id]?.first(where: { titleContains($0.title, needle) }) {
                return (tab, window)
            }
        }
        return nil
    }

    nonisolated static func needle(for saved: SavedWindow) -> String? {
        if let text = saved.matchText?.trimmingCharacters(in: .whitespaces), !text.isEmpty { return text }
        guard saved.kind == .project, let path = saved.path else { return nil }
        let name = (path as NSString).lastPathComponent
        return name.isEmpty ? nil : name
    }

    nonisolated static func titleContains(_ title: String, _ needle: String) -> Bool {
        title.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}
