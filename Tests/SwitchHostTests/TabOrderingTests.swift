import AppKit
import XCTest
@testable import SwitchinTosh

@MainActor
final class TabOrderingTests: XCTestCase {
    private let dia = "company.thebrowser.dia"

    private func tab(
        _ index: Int,
        window: Int = 1,
        bundle: String = "company.thebrowser.dia",
        pinned: Bool = false,
        active: Bool = false,
        title: String? = nil
    ) -> BrowserTab {
        BrowserTab(
            id: "\(bundle):\(window):\(index)",
            browserName: "Dia",
            bundleID: bundle,
            windowIndex: window,
            tabIndex: index,
            title: title ?? "Tab \(index)",
            url: "https://example.com/\(window)/\(index)",
            key: "key-\(window)-\(index)",
            isActive: active,
            windowName: "Window \(window)",
            windowBounds: nil,
            isPinned: pinned
        )
    }

    private func titles(_ tabs: [BrowserTab]) -> [String] {
        tabs.map(\.title)
    }

    private func rank(_ recency: TabRecency, _ tab: BrowserTab) -> UInt64 {
        recency.rank[TabRecency.key(tab)] ?? 0
    }

    private func browserWindow() -> WindowInfo {
        WindowInfo(
            id: 70,
            pid: 70,
            appName: "Dia",
            bounds: CGRect(x: 0, y: 0, width: 1200, height: 800),
            title: "Window 1",
            spaceID: 1,
            bundleID: dia
        )
    }

    private var spaces: PickerGrouping.Spaces {
        PickerGrouping.Spaces(currentIDs: [1], order: [1], labels: [1: ("Desktop 1", false)])
    }

    func testPinnedTabsFollowTheOthersAndKeepTheirOwnOrder() {
        let tabs = [tab(1, pinned: true), tab(2, pinned: true), tab(3), tab(4)]

        XCTAssertEqual(titles(TabOrdering().arrange(tabs)), ["Tab 3", "Tab 4", "Tab 1", "Tab 2"])
    }

    func testTabsYouMovedBetweenLeadNewestFirstAndUntouchedOnesKeepTheBrowserOrder() {
        let recency = TabRecency()
        let tabs = (1...5).map { tab($0) }
        recency.touch(tabs[3])
        recency.touch(tabs[1])

        let ordered = recency.ordering(pinned: .last).arrange(tabs)

        XCTAssertEqual(titles(ordered), ["Tab 2", "Tab 4", "Tab 1", "Tab 3", "Tab 5"])
    }

    func testAPinnedTabStaysBehindTheOthersEvenWhenItWasUsedLast() {
        let recency = TabRecency()
        let tabs = [tab(1, pinned: true), tab(2), tab(3)]
        recency.touch(tabs[2])
        recency.touch(tabs[0])

        XCTAssertEqual(titles(recency.ordering(pinned: .last).arrange(tabs)), ["Tab 3", "Tab 2", "Tab 1"])
    }

    func testHiddenDropsPinnedTabsAndKeepsTheRest() {
        let tabs = [tab(1, pinned: true), tab(2), tab(3, pinned: true), tab(4)]

        XCTAssertEqual(titles(TabOrdering(pinned: .hidden).arrange(tabs)), ["Tab 2", "Tab 4"])
    }

    func testTabsOfSeveralBrowsersAreRankedTogether() {
        let recency = TabRecency()
        let safari = tab(1, bundle: "com.apple.Safari", title: "S1")
        let first = tab(1, title: "D1")
        let second = tab(2, title: "D2")
        recency.touch(safari)
        recency.touch(second)

        let ordered = recency.ordering(pinned: .last).arrange([first, safari, second])

        XCTAssertEqual(titles(ordered), ["D2", "S1", "D1"])
    }

    func testObservingActiveTabsTouchesOnlyTheOnesThatBecameActive() {
        let recency = TabRecency()
        recency.observe([tab(1, active: true), tab(2), tab(3)])
        let firstRank = rank(recency, tab(1))
        XCTAssertGreaterThan(firstRank, 0)
        XCTAssertEqual(rank(recency, tab(2)), 0)

        recency.observe([tab(1, active: true), tab(2), tab(3)])
        XCTAssertEqual(rank(recency, tab(1)), firstRank)

        recency.observe([tab(1), tab(2, active: true), tab(3)])
        let secondRank = rank(recency, tab(2))
        XCTAssertGreaterThan(secondRank, firstRank)

        recency.observe([tab(1, active: true), tab(2), tab(3)])
        XCTAssertGreaterThan(rank(recency, tab(1)), secondRank)
    }

    func testTheFrontWindowsActiveTabIsTheNewestWhenSeveralArriveTogether() {
        let recency = TabRecency()
        let back = tab(1, window: 2, active: true)
        let front = tab(1, window: 1, active: true)

        recency.observe([front, back])

        XCTAssertGreaterThan(rank(recency, front), rank(recency, back))
    }

    func testTheOldestEntriesGoWhenTheMemoryIsFull() {
        let recency = TabRecency(capacity: 3)
        let tabs = (1...5).map { tab($0) }
        for tab in tabs { recency.touch(tab) }

        XCTAssertEqual(Set(recency.rank.keys), Set(tabs.suffix(3).map { TabRecency.key($0) }))
    }

    func testScriptRowsCarryThePinnedFlagWhenTheBrowserReportsIt() {
        let base = ["1", "2", "Inbox", "https://mail.example.com/", "k", "false", "Mail", ""]

        XCTAssertEqual(BrowserTabs.parse((base + ["true"]).joined(separator: "\t"), name: "Dia", bundleID: dia)?.isPinned, true)
        XCTAssertEqual(BrowserTabs.parse((base + ["false"]).joined(separator: "\t"), name: "Dia", bundleID: dia)?.isPinned, false)
        XCTAssertEqual(BrowserTabs.parse(base.joined(separator: "\t"), name: "Brave Browser", bundleID: "com.brave.Browser")?.isPinned, false)
    }

    func testEveryTabCardLooksUpTheSamePictureAsItsStripTab() {
        let terminal = WindowInfo(
            id: 60,
            pid: 60,
            appName: "Ghostty",
            bounds: CGRect(x: 0, y: 0, width: 1000, height: 700),
            title: "Ghostty 60",
            spaceID: 1,
            bundleID: "com.mitchellh.ghostty"
        )
        let appTabs = ["zsh", "vim"].enumerated().map { entry in
            AppTab(id: "\(entry.offset)|\(entry.element)", title: entry.element, detail: nil, isSelected: entry.offset == 0, key: "key-\(entry.element)")
        }
        let page = tab(3, active: true, title: "Spec")

        let cards = TabCardBuilder.build(windows: [terminal, browserWindow()], tabIndex: [60: appTabs], browserTabs: [page], frontWindowID: 70, spaces: spaces)

        let tabCards = cards.compactMap { card -> (TabCard, PickerTab)? in
            guard case .tab(let tab) = card.source else { return nil }
            return (card, tab)
        }
        XCTAssertEqual(tabCards.count, 3)
        for (card, tab) in tabCards { XCTAssertEqual(card.imageKey, tab.imageKey) }
    }

    func testTheWidgetListsAWindowsTabsInTheSameOrderAsTheStrip() {
        let tabs = [tab(1, pinned: true), tab(2, active: true), tab(3)]

        let cards = TabCardBuilder.build(windows: [browserWindow()], tabIndex: [:], browserTabs: tabs, frontWindowID: 70, spaces: spaces)

        XCTAssertEqual(cards.map(\.title), ["Tab 2", "Tab 3", "Tab 1"])
    }

    func testAWindowWhoseTabsAreAllHiddenStaysAsAWindowCard() {
        let tabs = [tab(1, pinned: true, active: true), tab(2, pinned: true)]

        let cards = TabCardBuilder.build(
            windows: [browserWindow()],
            tabIndex: [:],
            browserTabs: tabs,
            frontWindowID: 70,
            spaces: spaces,
            ordering: TabOrdering(pinned: .hidden)
        )

        XCTAssertEqual(cards.count, 1)
        guard case .window(let window) = cards[0].source else { return XCTFail("expected a window card") }
        XCTAssertEqual(window.id, 70)
    }

    func testTheStripShowsPinnedTabsLastBeforeAnyHistoryExists() {
        let prefs = SwitchPreferences.shared
        let saved = prefs.pinnedTabs
        prefs.pinnedTabs = .last
        defer { prefs.pinnedTabs = saved }
        let model = SwitchModel()
        let bundle = "test.strip.browser"

        model.browserTabs = [tab(1, bundle: bundle, pinned: true), tab(2, bundle: bundle), tab(3, bundle: bundle)]

        XCTAssertEqual(model.stripTabs.map(\.title), ["Tab 2", "Tab 3", "Tab 1"])
    }
}
