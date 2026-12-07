import Foundation

enum PinnedTabs: String, CaseIterable, Identifiable {
    case last
    case hidden

    var id: String { rawValue }

    var label: String {
        switch self {
        case .last: "Last"
        case .hidden: "Hidden"
        }
    }

    var detail: String {
        switch self {
        case .last: "Pinned tabs come after the tabs you move between, so those start the list. Dia and Arc say which tabs are pinned; for other browsers the tabs you used last come first."
        case .hidden: "Pinned tabs are left out of the tab lists. Only Dia and Arc say which tabs are pinned."
        }
    }
}

struct TabOrdering: Equatable {
    var pinned: PinnedTabs = .last
    var rank: [String: UInt64] = [:]

    func arrange(_ tabs: [BrowserTab]) -> [BrowserTab] {
        let kept = pinned == .hidden ? tabs.filter { !$0.isPinned } : tabs
        return kept.enumerated().sorted { lhs, rhs in
            if lhs.element.isPinned != rhs.element.isPinned { return !lhs.element.isPinned }
            let left = rank[TabRecency.key(lhs.element)] ?? 0
            let right = rank[TabRecency.key(rhs.element)] ?? 0
            if left != right { return left > right }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }
}

@MainActor
final class TabRecency {
    static let shared = TabRecency()

    private(set) var rank: [String: UInt64] = [:]
    private var sequence: UInt64 = 0
    private var activeNow: Set<String> = []
    private let capacity: Int

    init(capacity: Int = 400) {
        self.capacity = capacity
    }

    nonisolated static func key(_ tab: BrowserTab) -> String {
        "\(tab.bundleID)|\(tab.stableKey)"
    }

    func ordering(pinned: PinnedTabs) -> TabOrdering {
        TabOrdering(pinned: pinned, rank: rank)
    }

    func touch(_ tab: BrowserTab) {
        touch(key: Self.key(tab))
    }

    func observe(_ tabs: [BrowserTab]) {
        let active = tabs.filter(\.isActive)
        let arrived = active
            .filter { !activeNow.contains(Self.key($0)) }
            .sorted { $0.windowIndex > $1.windowIndex }
        for tab in arrived { touch(key: Self.key(tab)) }
        activeNow = Set(active.map(Self.key))
    }

    private func touch(key: String) {
        sequence &+= 1
        rank[key] = sequence
        guard rank.count > capacity else { return }
        let excess = rank.count - capacity
        for stale in rank.sorted(by: { $0.value < $1.value }).prefix(excess) { rank[stale.key] = nil }
    }
}
