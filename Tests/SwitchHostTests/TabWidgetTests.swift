import AppKit
import XCTest
@testable import SwitchinTosh

final class TabWidgetTests: XCTestCase {
    private func window(_ id: UInt32, _ app: String, bundle: String, space: Int, title: String = "", bounds: CGRect = CGRect(x: 0, y: 0, width: 1200, height: 800)) -> WindowInfo {
        WindowInfo(id: CGWindowID(id), pid: pid_t(id), appName: app, bounds: bounds, title: title.isEmpty ? "\(app) \(id)" : title, spaceID: space, bundleID: bundle)
    }

    private func tabs(_ titles: [String], selected: Int) -> [AppTab] {
        titles.enumerated().map { index, title in
            AppTab(id: "\(index)|\(title)", title: title, detail: nil, isSelected: index == selected, key: "key-\(title)")
        }
    }

    private var spaces: PickerGrouping.Spaces {
        PickerGrouping.Spaces(currentIDs: [1], order: [1, 2], labels: [1: ("Desktop 1", false), 2: ("Desktop 2", false)])
    }

    func testAWindowWithTabsBecomesTabCardsAndOtherWindowsStayWindowCards() {
        let front = window(10, "Ghostty", bundle: "com.mitchellh.ghostty", space: 1)
        let other = window(11, "Ghostty", bundle: "com.mitchellh.ghostty", space: 2)
        let cards = TabCardBuilder.build(
            windows: [front, other],
            tabIndex: [10: tabs(["zsh", "vim", "logs"], selected: 1), 11: []],
            browserTabs: [],
            frontWindowID: 10,
            spaces: spaces
        )

        XCTAssertEqual(cards.map(\.title), ["zsh", "vim", "logs", "Ghostty 11"])
        XCTAssertEqual(cards.map(\.isCurrent), [false, true, false, false])
        XCTAssertEqual(cards.map { $0.section.title }, ["Workspace 1", "Workspace 1", "Workspace 1", "Workspace 2"])
        XCTAssertEqual(TabCardBuilder.preselect(cards), 2)
        XCTAssertTrue(cards[0].imageKey?.hasSuffix("key-zsh") == true)
        let sections = PickerSections.runs(cards) { $0.section }
        XCTAssertEqual(sections.map(\.range), [0..<3, 3..<4])
    }

    func testTheCurrentWorkspaceComesBeforeOthersEvenWhenItsWindowIsOlder() {
        let remote = window(20, "Ghostty", bundle: "com.mitchellh.ghostty", space: 2)
        let local = window(21, "Ghostty", bundle: "com.mitchellh.ghostty", space: 1)
        let cards = TabCardBuilder.build(
            windows: [remote, local],
            tabIndex: [20: tabs(["a", "b"], selected: 0), 21: tabs(["c", "d"], selected: 0)],
            browserTabs: [],
            frontWindowID: 20,
            spaces: spaces
        )

        XCTAssertEqual(cards.map(\.title), ["c", "d", "a", "b"])
    }

    func testBrowserWindowsAreMatchedByBoundsThenByTitle() {
        let docs = window(30, "Dia", bundle: "company.thebrowser.dia", space: 1, title: "Docs", bounds: CGRect(x: 0, y: 0, width: 1000, height: 800))
        let mail = window(31, "Dia", bundle: "company.thebrowser.dia", space: 2, title: "Mail", bounds: CGRect(x: 100, y: 100, width: 900, height: 700))
        let tabs = [
            BrowserTab(id: "dia:1:1", browserName: "Dia", bundleID: "company.thebrowser.dia", windowIndex: 1, tabIndex: 1, title: "Inbox", url: "https://mail.example.com/", key: "t-inbox", isActive: true, windowName: "Mail", windowBounds: CGRect(x: 100, y: 100, width: 900, height: 700)),
            BrowserTab(id: "dia:2:1", browserName: "Dia", bundleID: "company.thebrowser.dia", windowIndex: 2, tabIndex: 1, title: "Spec", url: "https://docs.example.com/", key: "t-spec", isActive: true, windowName: "Docs", windowBounds: nil),
        ]
        let matches = BrowserWindowMatcher.match(windows: [docs, mail], tabs: tabs)

        XCTAssertEqual(matches["company.thebrowser.dia:1"]?.id, 31)
        XCTAssertEqual(matches["company.thebrowser.dia:2"]?.id, 30)
        let active = BrowserWindowMatcher.activeTabs(windows: [docs, mail], tabs: tabs)
        XCTAssertEqual(active[31]?.key, "t-inbox")
        XCTAssertEqual(active[30]?.key, "t-spec")
    }

    func testDiaWindowsWithAProfilePrefixAndAnEllipsisStillMatchTheirScriptNames() {
        let work = window(40, "Dia", bundle: "company.thebrowser.dia", space: 1, title: "Work: Excalidraw Whitebo…")
        let home = window(41, "Dia", bundle: "company.thebrowser.dia", space: 1, title: "Home: Weekend plans")
        let tabs = [
            BrowserTab(id: "dia:1:1", browserName: "Dia", bundleID: "company.thebrowser.dia", windowIndex: 1, tabIndex: 1, title: "Excalidraw Whiteboard", url: "https://excalidraw.com/", key: "a", isActive: true, windowName: "Excalidraw Whiteboard", windowBounds: nil),
            BrowserTab(id: "dia:2:1", browserName: "Dia", bundleID: "company.thebrowser.dia", windowIndex: 2, tabIndex: 1, title: "Weekend plans", url: "https://plans.example.com/", key: "b", isActive: true, windowName: "Weekend plans", windowBounds: nil),
        ]
        let matches = BrowserWindowMatcher.match(windows: [work, home], tabs: tabs)

        XCTAssertEqual(matches["company.thebrowser.dia:1"]?.id, 40)
        XCTAssertEqual(matches["company.thebrowser.dia:2"]?.id, 41)
    }

    func testScriptBoundsBecomeARectAndGarbageIsRejected() {
        XCTAssertEqual(BrowserTabs.bounds(from: "10,20,1010,820"), CGRect(x: 10, y: 20, width: 1000, height: 800))
        XCTAssertNil(BrowserTabs.bounds(from: ""))
        XCTAssertNil(BrowserTabs.bounds(from: "0,0,0,0"))
    }

    func testScriptRowsBecomeBrowserTabsWithTheirFields() {
        let row = ["2", "5", "Inbox", "https://mail.example.com/", "tab-5", "true", "Mail", "100,100,1000,800"].joined(separator: "\t")
        let tab = BrowserTabs.parse(row, name: "Dia", bundleID: "company.thebrowser.dia")

        XCTAssertEqual(tab?.windowIndex, 2)
        XCTAssertEqual(tab?.tabIndex, 5)
        XCTAssertEqual(tab?.title, "Inbox")
        XCTAssertEqual(tab?.key, "tab-5")
        XCTAssertEqual(tab?.isActive, true)
        XCTAssertEqual(tab?.windowBounds, CGRect(x: 100, y: 100, width: 900, height: 700))
    }

    func testAnUntitledTabShowsItsAddressAndARowWithoutSeparatorsIsRejected() {
        let untitled = ["1", "3", "", "https://a.example.com/", "k", "false", "", ""].joined(separator: "\t")
        XCTAssertEqual(BrowserTabs.parse(untitled, name: "Brave Browser", bundleID: "com.brave.Browser")?.title, "https://a.example.com/")
        XCTAssertNil(BrowserTabs.parse("1tab3tabInboxtabhttps://x", name: "Brave Browser", bundleID: "com.brave.Browser"))
    }
}

@MainActor
final class TabImageCacheTests: XCTestCase {
    private func image() -> NSImage {
        NSImage(size: NSSize(width: 4, height: 4))
    }

    func testARemovedTabLosesItsImageWhileTheOthersStay() {
        let cache = TabImageCache()
        for tab in ["one", "two", "three"] {
            cache.store(image(), for: TabImageCache.key(bundleID: "com.test.term", pid: 1, tab: tab))
        }
        cache.store(image(), for: TabImageCache.key(bundleID: "com.test.other", pid: 2, tab: "one"))

        cache.prune(bundleID: "com.test.term", pid: 1, keeping: ["one", "three"])

        XCTAssertNotNil(cache.image(for: TabImageCache.key(bundleID: "com.test.term", pid: 1, tab: "one")))
        XCTAssertNil(cache.image(for: TabImageCache.key(bundleID: "com.test.term", pid: 1, tab: "two")))
        XCTAssertNotNil(cache.image(for: TabImageCache.key(bundleID: "com.test.term", pid: 1, tab: "three")))
        XCTAssertNotNil(cache.image(for: TabImageCache.key(bundleID: "com.test.other", pid: 2, tab: "one")))
    }

    func testAQuitAppLosesAllItsImages() {
        let cache = TabImageCache()
        cache.store(image(), for: TabImageCache.key(bundleID: "com.test.gone", pid: 1, tab: "one"))
        cache.store(image(), for: TabImageCache.key(bundleID: "com.test.alive", pid: 2, tab: "one"))

        cache.purge(keepingOwners: ["com.test.alive"])

        XCTAssertEqual(cache.count, 1)
        XCTAssertNotNil(cache.image(for: TabImageCache.key(bundleID: "com.test.alive", pid: 2, tab: "one")))
    }

    func testTheLeastRecentlyUsedImageIsDroppedAtCapacity() {
        let cache = TabImageCache(capacity: 2)
        let first = TabImageCache.key(bundleID: "a", pid: 1, tab: "1")
        let second = TabImageCache.key(bundleID: "a", pid: 1, tab: "2")
        let third = TabImageCache.key(bundleID: "a", pid: 1, tab: "3")
        cache.store(image(), for: first)
        cache.store(image(), for: second)
        _ = cache.image(for: first)
        cache.store(image(), for: third)

        XCTAssertNotNil(cache.image(for: first))
        XCTAssertNil(cache.image(for: second))
        XCTAssertNotNil(cache.image(for: third))
    }

    func testStoringTheSameImageAgainDoesNotChurnTheView() {
        let cache = TabImageCache()
        let shared = image()
        let key = TabImageCache.key(bundleID: "a", pid: 1, tab: "1")
        cache.store(shared, for: key)
        let revision = cache.revision
        cache.store(shared, for: key)

        XCTAssertEqual(cache.revision, revision)
    }
}

@MainActor
final class ScrollBoostTests: XCTestCase {
    private final class FlippedView: NSView {
        override var isFlipped: Bool { true }
    }

    private func scrollView(contentHeight: CGFloat, startingAt y: CGFloat) -> NSScrollView {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 300))
        scroll.documentView = FlippedView(frame: NSRect(x: 0, y: 0, width: 300, height: contentHeight))
        scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(scroll.contentView)
        return scroll
    }

    private func move(_ scroll: NSScrollView, to y: CGFloat) {
        scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    func testTheBoostAddsToTheMovementInWhicheverDirectionItWent() {
        let scroll = scrollView(contentHeight: 2000, startingAt: 600)

        move(scroll, to: 640)
        ScrollBoost.amplify(scroll, from: 600, factor: 2)
        XCTAssertEqual(scroll.contentView.bounds.origin.y, 680, accuracy: 0.001)

        move(scroll, to: 560)
        ScrollBoost.amplify(scroll, from: 600, factor: 2.5)
        XCTAssertEqual(scroll.contentView.bounds.origin.y, 500, accuracy: 0.001)
    }

    func testTheBoostStopsAtTheEndsOfTheContent() {
        let scroll = scrollView(contentHeight: 1000, startingAt: 650)

        move(scroll, to: 690)
        ScrollBoost.amplify(scroll, from: 650, factor: 4)
        XCTAssertEqual(scroll.contentView.bounds.origin.y, 700, accuracy: 0.001)

        move(scroll, to: 20)
        ScrollBoost.amplify(scroll, from: 60, factor: 4)
        XCTAssertEqual(scroll.contentView.bounds.origin.y, 0, accuracy: 0.001)
    }

    func testAScrollThatDidNotMoveStaysPut() {
        let scroll = scrollView(contentHeight: 1000, startingAt: 300)

        ScrollBoost.amplify(scroll, from: 300, factor: 3)
        XCTAssertEqual(scroll.contentView.bounds.origin.y, 300, accuracy: 0.001)
    }
}
