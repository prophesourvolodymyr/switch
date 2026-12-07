import CoreGraphics
import Foundation

struct TabCard: Identifiable, Equatable {
    enum Source: Equatable {
        case tab(PickerTab)
        case window(WindowInfo)
    }

    let id: String
    let source: Source
    let title: String
    let detail: String?
    let appName: String
    let bundleID: String?
    let pid: pid_t
    let imageKey: String?
    let windowID: CGWindowID?
    let aspect: CGSize
    let isCurrent: Bool
    let section: PickerSectionKey

    var searchText: String {
        [title, detail ?? "", appName, section.title ?? "", section.detail ?? ""].joined(separator: " ")
    }
}

enum BrowserWindowMatcher {
    static func groupKey(_ tab: BrowserTab) -> String {
        "\(tab.bundleID):\(tab.windowIndex)"
    }

    static func match(windows: [WindowInfo], tabs: [BrowserTab]) -> [String: WindowInfo] {
        var result: [String: WindowInfo] = [:]
        var claimed = Set<CGWindowID>()
        let groups = Dictionary(grouping: tabs, by: groupKey).values
            .sorted { ($0[0].bundleID, $0[0].windowIndex) < ($1[0].bundleID, $1[0].windowIndex) }
        let scriptedWindows = Dictionary(grouping: groups, by: { $0[0].bundleID }).mapValues(\.count)
        for group in groups {
            let sample = group[0]
            let candidates = windows.filter { $0.bundleID == sample.bundleID && !claimed.contains($0.id) }
            let alone = candidates.count == 1 && scriptedWindows[sample.bundleID] == 1
            guard let found = alone ? candidates.first : pick(candidates, name: sample.windowName, bounds: sample.windowBounds) else {
                continue
            }
            claimed.insert(found.id)
            result[groupKey(sample)] = found
        }
        return result
    }

    static func activeTabs(windows: [WindowInfo], tabs: [BrowserTab]) -> [CGWindowID: BrowserTab] {
        let matches = match(windows: windows, tabs: tabs)
        var active: [CGWindowID: BrowserTab] = [:]
        for tab in tabs where tab.isActive {
            if let window = matches[groupKey(tab)] { active[window.id] = tab }
        }
        return active
    }

    private static func pick(_ candidates: [WindowInfo], name: String, bounds: CGRect?) -> WindowInfo? {
        var pool = candidates
        if let bounds {
            let exact = pool.filter { near($0.bounds, bounds) }
            if exact.count == 1 { return exact[0] }
            if !exact.isEmpty { pool = exact }
        }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        return pool.first { titleMatches($0.title, trimmed) }
    }

    private static func near(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 3 && abs(a.minY - b.minY) < 3 && abs(a.width - b.width) < 3 && abs(a.height - b.height) < 3
    }

    private static func titleMatches(_ windowTitle: String, _ scripted: String) -> Bool {
        guard !windowTitle.isEmpty else { return false }
        if windowTitle == scripted || windowTitle.hasPrefix(scripted) || scripted.hasPrefix(windowTitle) || windowTitle.contains(scripted) {
            return true
        }
        var stem = windowTitle
        if stem.hasSuffix("…") { stem.removeLast() }
        stem = stem.trimmingCharacters(in: .whitespaces)
        guard stem.count >= 6 else { return false }
        if scripted.hasPrefix(stem) { return true }
        guard let colon = stem.range(of: ": ") else { return false }
        let tail = String(stem[colon.upperBound...])
        return tail.count >= 6 && scripted.hasPrefix(tail)
    }
}

enum TabCardBuilder {
    static let defaultAspect = CGSize(width: 1440, height: 900)

    private struct Group {
        let key: PickerSectionKey
        let rank: (Int, Int, Int, Int)
        var cards: [TabCard]
    }

    static func build(
        windows: [WindowInfo],
        tabIndex: [CGWindowID: [AppTab]],
        browserTabs: [BrowserTab],
        frontWindowID: CGWindowID?,
        spaces: PickerGrouping.Spaces,
        ordering: TabOrdering = TabOrdering()
    ) -> [TabCard] {
        let browserWindows = windows.filter { BrowserTabs.handles(bundleID: $0.bundleID) }
        let bundles = Set(browserWindows.compactMap(\.bundleID))
        let relevantTabs = browserTabs.filter { bundles.contains($0.bundleID) }
        let matches = BrowserWindowMatcher.match(windows: browserWindows, tabs: relevantTabs)
        let order = Dictionary(windows.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        let multipleGroups = windows.count > 1 || Set(relevantTabs.map(BrowserWindowMatcher.groupKey)).count > 1
        var groups: [Group] = []

        func rank(for window: WindowInfo?, fallback: Int) -> (Int, Int, Int, Int) {
            let spaceID = window?.spaceID
            let current = spaceID.map { spaces.currentIDs.contains($0) } ?? false
            let position = spaceID.flatMap { spaces.order.firstIndex(of: $0) } ?? Int.max
            let front = window?.id == frontWindowID && frontWindowID != nil
            return (current ? 0 : 1, position, front ? 0 : 1, window.flatMap { order[$0.id] } ?? fallback)
        }

        func sectionKey(id: String, window: WindowInfo?, appName: String, bundleID: String?, pid: pid_t, windowTitle: String) -> PickerSectionKey {
            let info = window?.spaceID.flatMap { spaces.labels[$0] }
            let title: String
            if info?.isFullscreen == true {
                title = "\(appName) full screen"
            } else if let info {
                title = PickerGrouping.workspaceTitle(info.label)
            } else {
                title = appName
            }
            let trimmed = windowTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let detail = multipleGroups && !trimmed.isEmpty && trimmed != title ? trimmed : nil
            return PickerSectionKey(id: id, title: title, detail: detail, icon: .app(bundleID: bundleID, pid: pid))
        }

        func aspect(of window: WindowInfo?) -> CGSize {
            guard let size = window?.bounds.size, size.width > 1, size.height > 1 else { return defaultAspect }
            return size
        }

        for window in windows where !BrowserTabs.handles(bundleID: window.bundleID) && !window.isWindowless {
            let key = sectionKey(id: "window:\(window.id)", window: window, appName: window.appName, bundleID: window.bundleID, pid: window.pid, windowTitle: window.title)
            let tabs = tabIndex[window.id] ?? []
            let cards: [TabCard]
            if tabs.count >= 2 {
                cards = tabs.map { tab in
                    TabCard(
                        id: "tab:\(window.id):\(tab.id)",
                        source: .tab(PickerTab(app: tab, window: window)),
                        title: tab.title,
                        detail: nil,
                        appName: window.appName,
                        bundleID: window.bundleID,
                        pid: window.pid,
                        imageKey: TabImageCache.key(bundleID: window.bundleID, pid: window.pid, tab: tab.stableKey),
                        windowID: window.id,
                        aspect: aspect(of: window),
                        isCurrent: window.id == frontWindowID && tab.isSelected,
                        section: key
                    )
                }
            } else {
                cards = [windowCard(window, key: key, isFront: window.id == frontWindowID, aspect: aspect(of: window))]
            }
            groups.append(Group(key: key, rank: rank(for: window, fallback: groups.count), cards: cards))
        }

        var matchedWindowIDs = Set<CGWindowID>()
        let tabGroups = Dictionary(grouping: relevantTabs, by: BrowserWindowMatcher.groupKey).values
            .sorted { ($0[0].bundleID, $0[0].windowIndex) < ($1[0].bundleID, $1[0].windowIndex) }
        for tabs in tabGroups {
            let sample = tabs[0]
            let window = matches[BrowserWindowMatcher.groupKey(sample)]
            if let window { matchedWindowIDs.insert(window.id) }
            let pid = window?.pid ?? 0
            let key = sectionKey(
                id: "browser:\(BrowserWindowMatcher.groupKey(sample))",
                window: window,
                appName: sample.browserName,
                bundleID: sample.bundleID,
                pid: pid,
                windowTitle: window?.title ?? sample.windowName
            )
            let arranged = ordering.arrange(tabs.sorted { $0.tabIndex < $1.tabIndex })
            let cards = arranged.map { tab in
                TabCard(
                    id: "browser:\(tab.id)",
                    source: .tab(PickerTab(browser: tab)),
                    title: tab.title,
                    detail: tab.host,
                    appName: tab.browserName,
                    bundleID: tab.bundleID,
                    pid: pid,
                    imageKey: TabImageCache.key(bundleID: tab.bundleID, pid: pid, tab: tab.stableKey),
                    windowID: window?.id,
                    aspect: aspect(of: window),
                    isCurrent: window != nil && window?.id == frontWindowID && tab.isActive,
                    section: key
                )
            }
            guard !cards.isEmpty else {
                if let window {
                    groups.append(Group(
                        key: key,
                        rank: rank(for: window, fallback: windows.count + groups.count),
                        cards: [windowCard(window, key: key, isFront: window.id == frontWindowID, aspect: aspect(of: window))]
                    ))
                }
                continue
            }
            groups.append(Group(key: key, rank: rank(for: window, fallback: windows.count + groups.count), cards: cards))
        }

        for window in browserWindows where !matchedWindowIDs.contains(window.id) {
            let key = sectionKey(id: "window:\(window.id)", window: window, appName: window.appName, bundleID: window.bundleID, pid: window.pid, windowTitle: window.title)
            groups.append(Group(
                key: key,
                rank: rank(for: window, fallback: groups.count),
                cards: [windowCard(window, key: key, isFront: window.id == frontWindowID, aspect: aspect(of: window))]
            ))
        }

        return groups.sorted { $0.rank < $1.rank }.flatMap(\.cards)
    }

    static func preselect(_ cards: [TabCard]) -> Int {
        guard cards.count > 1, let current = cards.firstIndex(where: \.isCurrent) else { return 0 }
        return (current + 1) % cards.count
    }

    private static func windowCard(_ window: WindowInfo, key: PickerSectionKey, isFront: Bool, aspect: CGSize) -> TabCard {
        TabCard(
            id: "window:\(window.id)",
            source: .window(window),
            title: window.title.isEmpty ? window.appName : window.title,
            detail: window.title.isEmpty ? nil : window.appName,
            appName: window.appName,
            bundleID: window.bundleID,
            pid: window.pid,
            imageKey: nil,
            windowID: window.id,
            aspect: aspect,
            isCurrent: isFront,
            section: key
        )
    }
}
