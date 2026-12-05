import CoreGraphics
import Foundation

struct PickerSectionKey: Hashable {
    enum Icon: Hashable {
        case none
        case workspace(isCurrent: Bool)
        case fullscreen
        case windowless
        case app(bundleID: String?, pid: pid_t)
    }

    let id: String
    let title: String?
    let detail: String?
    let icon: Icon
    var placeholder = false

    static let flat = PickerSectionKey(id: "flat", title: nil, detail: nil, icon: .none)
    static let recent = PickerSectionKey(id: "recent", title: nil, detail: nil, icon: .none)
}

struct PickerSection: Equatable {
    let key: PickerSectionKey
    let range: Range<Int>

    var hasTitle: Bool { key.title != nil }
}

enum PickerSections {
    static func runs<Item>(_ items: [Item], key: (Item) -> PickerSectionKey?) -> [PickerSection] {
        var sections: [PickerSection] = []
        var start = 0
        var current: PickerSectionKey?
        for (index, item) in items.enumerated() {
            let itemKey = key(item) ?? .flat
            if let open = current, open.id == itemKey.id { continue }
            if let open = current { sections.append(PickerSection(key: open, range: start..<index)) }
            current = itemKey
            start = index
        }
        if let open = current { sections.append(PickerSection(key: open, range: start..<items.count)) }
        return sections.contains(where: \.hasTitle) ? sections : []
    }

    static func grouped(_ items: [WindowInfo], keys: [CGWindowID: PickerSectionKey], order: [PickerSectionKey]) -> [PickerSection] {
        inserting(placeholders: order, into: runs(items) { keys[$0.id] }, total: items.count)
    }

    static func inserting(placeholders order: [PickerSectionKey], into runs: [PickerSection], total: Int) -> [PickerSection] {
        guard !runs.isEmpty, order.contains(where: \.placeholder) else { return runs }
        let byID = Dictionary(runs.map { ($0.key.id, $0) }, uniquingKeysWith: { first, _ in first })
        let known = Set(order.map(\.id))
        guard runs.allSatisfy({ known.contains($0.key.id) }) else { return runs }
        var result: [PickerSection] = []
        for (index, key) in order.enumerated() {
            if let run = byID[key.id] {
                result.append(run)
            } else if key.placeholder {
                let start = order[(index + 1)...].lazy.compactMap { byID[$0.id]?.range.lowerBound }.first ?? total
                result.append(PickerSection(key: key, range: start..<start))
            }
        }
        return result
    }
}

enum PickerGrouping {
    struct Spaces {
        var currentIDs: Set<Int> = []
        var order: [Int] = []
        var labels: [Int: (label: String, isFullscreen: Bool)] = [:]
    }

    struct Result {
        let windows: [WindowInfo]
        let keys: [CGWindowID: PickerSectionKey]
        var order: [PickerSectionKey] = []
    }

    static func arrange(_ ordered: [WindowInfo], recentCount: Int, spaces: Spaces) -> Result {
        let recentCount = max(recentCount, 1)
        guard ordered.count > recentCount else { return Result(windows: ordered, keys: [:]) }
        let recents = Array(ordered.prefix(recentCount))
        let rest = Array(ordered.dropFirst(recentCount))
        let windowed = rest.filter { !$0.isWindowless }
        let windowless = rest.filter(\.isWindowless)
        let spreadAcrossSpaces = Set(ordered.filter { !$0.isWindowless }.map { $0.spaceID ?? -1 }).count > 1
        guard spreadAcrossSpaces else {
            return Result(windows: recents + appGrouped(windowed) + windowless, keys: [:])
        }

        var keys: [CGWindowID: PickerSectionKey] = [:]
        var order: [PickerSectionKey] = [.recent]
        for window in recents { keys[window.id] = .recent }

        var bySpace: [Int: [WindowInfo]] = [:]
        for window in windowed { bySpace[window.spaceID ?? -1, default: []].append(window) }
        var covered: [Int: [WindowInfo]] = [:]
        for window in recents where !window.isWindowless {
            guard let spaceID = window.spaceID, bySpace[spaceID] == nil else { continue }
            covered[spaceID, default: []].append(window)
        }
        let ranked = (Array(bySpace.keys) + Array(covered.keys)).sorted { rank($0, spaces) < rank($1, spaces) }

        var arranged = recents
        for spaceID in ranked {
            if let inRecent = covered[spaceID] {
                order.append(sectionKey(spaceID: spaceID, members: inRecent, spaces: spaces, placeholder: true))
                continue
            }
            let members = appGrouped(bySpace[spaceID] ?? [])
            let key = sectionKey(spaceID: spaceID, members: members, spaces: spaces)
            for window in members { keys[window.id] = key }
            order.append(key)
            arranged += members
        }
        if !windowless.isEmpty {
            let key = PickerSectionKey(id: "windowless", title: "No windows", detail: nil, icon: .windowless)
            for window in windowless { keys[window.id] = key }
            order.append(key)
            arranged += windowless
        }
        return Result(windows: arranged, keys: keys, order: order)
    }

    static func appGrouped(_ windows: [WindowInfo]) -> [WindowInfo] {
        var order: [String] = []
        var buckets: [String: [WindowInfo]] = [:]
        for window in windows {
            let app = window.bundleID ?? "pid:\(window.pid)"
            if buckets[app] == nil { order.append(app) }
            buckets[app, default: []].append(window)
        }
        return order.flatMap { buckets[$0] ?? [] }
    }

    static func workspaceTitle(_ label: String) -> String {
        label.replacingOccurrences(of: "Desktop", with: "Workspace")
    }

    private static func rank(_ spaceID: Int, _ spaces: Spaces) -> (Int, Int) {
        (spaces.currentIDs.contains(spaceID) ? 0 : 1, spaces.order.firstIndex(of: spaceID) ?? Int.max)
    }

    private static func sectionKey(spaceID: Int, members: [WindowInfo], spaces: Spaces, placeholder: Bool = false) -> PickerSectionKey {
        let info = spaces.labels[spaceID]
        let id = placeholder ? "in-recent:\(spaceID)" : "space:\(spaceID)"
        let detail = placeholder ? "In Recent" : nil
        if info?.isFullscreen == true {
            let app = members.first?.appName ?? "Full screen"
            return PickerSectionKey(id: id, title: "\(app) full screen", detail: detail, icon: .fullscreen, placeholder: placeholder)
        }
        let title = info.map { workspaceTitle($0.label) } ?? "Other"
        return PickerSectionKey(
            id: id,
            title: title,
            detail: detail,
            icon: .workspace(isCurrent: spaces.currentIDs.contains(spaceID)),
            placeholder: placeholder
        )
    }
}
