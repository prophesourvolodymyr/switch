import AppKit
import XCTest
@testable import SwitchinTosh

@MainActor
final class SavedWindowsTests: XCTestCase {
    private let dia = "company.thebrowser.dia"
    private let ghostty = "com.mitchellh.ghostty"

    private func temporaryStores() -> (store: SavedWindowStore, history: ProjectHistory, directory: URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("saved-windows-" + UUID().uuidString, isDirectory: true)
        let store = SavedWindowStore(directory: directory)
        let history = ProjectHistory(directory: directory)
        let previousStore = SavedWindowStore.shared
        let previousHistory = ProjectHistory.shared
        SavedWindowStore.shared = store
        ProjectHistory.shared = history
        addTeardownBlock {
            await MainActor.run {
                SavedWindowStore.shared = previousStore
                ProjectHistory.shared = previousHistory
            }
            try? FileManager.default.removeItem(at: directory)
        }
        return (store, history, directory)
    }

    private func window(_ id: UInt32, bundle: String, title: String, app: String = "App", windowless: Bool = false, pid: pid_t = 99_999) -> WindowInfo {
        WindowInfo(
            id: CGWindowID(id),
            pid: pid,
            appName: app,
            bounds: CGRect(x: 0, y: 0, width: 1000, height: 700),
            title: title,
            spaceID: 1,
            isWindowless: windowless,
            bundleID: bundle
        )
    }

    private func tab(_ index: Int, url: String, bundle: String? = nil, title: String = "Page") -> BrowserTab {
        BrowserTab(
            id: "tab-\(index)",
            browserName: "Dia",
            bundleID: bundle ?? dia,
            windowIndex: 1,
            tabIndex: index,
            title: title,
            url: url,
            key: "key-\(index)",
            isActive: false,
            windowName: "Window",
            windowBounds: nil
        )
    }

    private func site(_ url: String, mode: SiteMatch = .page, bundle: String? = nil) -> SavedWindowDraft {
        SavedWindowDraft(kind: .website, bundleID: bundle ?? dia, appName: "Dia", title: "Site", url: url, siteMatch: mode)
    }

    private func project(_ path: String?, match: String? = nil) -> SavedWindowDraft {
        SavedWindowDraft(kind: .project, bundleID: ghostty, appName: "Ghostty", title: "Project", path: path, matchText: match)
    }

    private func app(_ bundle: String, name: String = "Figma") -> SavedWindowDraft {
        SavedWindowDraft(kind: .app, bundleID: bundle, appName: name, title: name)
    }

    func testNamesKeepOnlyWhatTheSearchBarCanType() {
        XCTAssertEqual(LauncherNames.clean("  GitHub  Repo 2! "), "github repo")
        XCTAssertNil(LauncherNames.clean("123 !!"))
        XCTAssertEqual(LauncherNames.clean(String(repeating: "a", count: 50))?.count, LauncherNames.maxLength)
        XCTAssertEqual(LauncherNames.key("Café   Bar"), LauncherNames.key("cafe bar"))
    }

    func testASiteMatchesByHostAndPathPrefixIgnoringSchemeWwwQueryAndFragment() {
        let saved = "https://github.com/org/repo"

        XCTAssertTrue(SiteURL.matches(saved: saved, candidate: "http://www.github.com/org/repo/issues?x=1#top", mode: .page))
        XCTAssertFalse(SiteURL.matches(saved: saved, candidate: "https://github.com/org/repository", mode: .page))
        XCTAssertFalse(SiteURL.matches(saved: saved, candidate: "https://github.com/org", mode: .page))
        XCTAssertTrue(SiteURL.matches(saved: saved, candidate: "https://github.com/other/thing", mode: .host))
        XCTAssertFalse(SiteURL.matches(saved: saved, candidate: "https://gist.github.com/org/repo", mode: .host))
        XCTAssertTrue(SiteURL.matches(saved: "https://mail.example.com/", candidate: "https://mail.example.com/u/0/#inbox", mode: .page))
    }

    func testSavingANameMovesItFromOtherWindowsAndDropsWindowsLeftWithoutNames() {
        let (store, _, _) = temporaryStores()
        let first = store.save(draft: app("com.test.one", name: "One"), names: ["gh", "code"])
        let second = store.save(draft: app("com.test.two", name: "Two"), names: ["gh"])

        XCTAssertEqual(store.match(name: "gh")?.id, second?.id)
        XCTAssertEqual(store.window(withID: first!.id)?.names, ["code"])

        store.save(draft: app("com.test.three", name: "Three"), names: ["Code"])

        XCTAssertNil(store.window(withID: first!.id))
        XCTAssertEqual(store.windows.count, 2)
    }

    func testTheStoreSurvivesARelaunchAndKeepsUseCounts() {
        let (store, _, directory) = temporaryStores()
        let saved = store.save(draft: site("https://example.com/a"), names: ["ex", "example"])!
        store.recordUse(saved.id)
        store.recordUse(saved.id)

        let reopened = SavedWindowStore(directory: directory)

        XCTAssertEqual(reopened.match(name: "EXAMPLE")?.id, saved.id)
        XCTAssertEqual(reopened.window(withID: saved.id)?.useCount, 2)
        XCTAssertNotNil(reopened.existing(for: site("https://www.example.com/a?q=1")))
        reopened.delete(saved.id)
        XCTAssertTrue(SavedWindowStore(directory: directory).windows.isEmpty)
    }

    func testAWebsiteNameFocusesTheMostRecentMatchingTabAndOpensWhenNoneIsOpen() {
        let saved = site("https://github.com/org/repo").makeWindow(names: ["gh"])
        let older = tab(1, url: "https://github.com/org/repo/pulls")
        let newer = tab(2, url: "https://github.com/org/repo/issues")
        let elsewhere = tab(3, url: "https://github.com/org/repo", bundle: "com.google.Chrome")
        let rank = [TabRecency.key(newer): UInt64(9), TabRecency.key(older): UInt64(3)]

        let open = LauncherResolver.action(for: saved, context: LauncherContext(windows: [], browserTabs: [older, newer, elsewhere], rank: rank))
        let closed = LauncherResolver.action(for: saved, context: LauncherContext(windows: [], browserTabs: [elsewhere], rank: rank))

        XCTAssertEqual(open, .focusTab(newer))
        XCTAssertEqual(closed, .open(saved))
    }

    func testAProjectNameFocusesTheWindowWhoseTitleHoldsTheFolderName() {
        let saved = project("/Users/me/GSpace/Everthink/EverStore").makeWindow(names: ["store"])
        let match = window(1, bundle: ghostty, title: "…/GSpace/Everthink/EverStore")
        let agent = window(2, bundle: ghostty, title: "π > AGENT: Match widget styles")
        let otherApp = window(3, bundle: "com.apple.Terminal", title: "EverStore")

        XCTAssertEqual(LauncherResolver.action(for: saved, context: LauncherContext(windows: [agent, otherApp, match], browserTabs: [])), .focusWindow(match))
        XCTAssertEqual(LauncherResolver.action(for: saved, context: LauncherContext(windows: [agent, otherApp], browserTabs: [])), .open(saved))
    }

    func testAProjectOpenInABackgroundTerminalTabIsFocusedThereInsteadOfReopened() {
        let saved = project("/Users/me/GSpace/Everthink/EverStore").makeWindow(names: ["store"])
        let front = window(1, bundle: ghostty, title: "π > AGENT: Match widget styles")
        let other = window(2, bundle: ghostty, title: "…/GSpace/Next:Open/AuraBox")
        let hidden = AppTab(id: "2|…/GSpace/Everthink/EverStore", title: "…/GSpace/Everthink/EverStore", detail: nil, isSelected: false, key: nil)
        let shown = AppTab(id: "0|zsh", title: "zsh", detail: nil, isSelected: true, key: nil)

        let indexed = LauncherContext(windows: [front, other], browserTabs: [], tabIndex: [1: [shown], 2: [shown, hidden]])
        let unindexed = LauncherContext(windows: [front, other], browserTabs: [])

        XCTAssertEqual(LauncherResolver.action(for: saved, context: indexed), .focusAppTab(hidden, other))
        XCTAssertEqual(LauncherResolver.action(for: saved, context: unindexed), .open(saved))
    }

    func testAProjectWithNothingToRecogniseItByAlwaysOpens() {
        let saved = project(nil).makeWindow(names: ["x"])

        let action = LauncherResolver.action(for: saved, context: LauncherContext(windows: [window(1, bundle: ghostty, title: "anything")], browserTabs: []))

        XCTAssertEqual(action, .open(saved))
    }

    func testAnAppNameFocusesItsFirstRealWindowAndOpensWhenItHasNone() {
        let saved = app("com.test.figma").makeWindow(names: ["fig"])
        let ghost = window(0xF000_0001, bundle: "com.test.figma", title: "", windowless: true)
        let real = window(5, bundle: "com.test.figma", title: "Design")

        XCTAssertEqual(LauncherResolver.action(for: saved, context: LauncherContext(windows: [ghost, real], browserTabs: [])), .focusWindow(real))
        XCTAssertEqual(LauncherResolver.action(for: saved, context: LauncherContext(windows: [ghost], browserTabs: [])), .focusWindow(ghost))
        XCTAssertEqual(LauncherResolver.action(for: saved, context: LauncherContext(windows: [], browserTabs: [])), .open(saved))
    }

    func testSuggestionsHideProjectsThatAreOpenOrGoneAndRankTheRest() {
        let now = Date()
        func record(_ path: String, seen: TimeInterval) -> ProjectRecord {
            ProjectRecord(bundleID: ghostty, appName: "Ghostty", path: path, firstSeen: now, lastSeen: now.addingTimeInterval(seen), seenCount: 1)
        }
        let open = record("/p/blog-open", seen: 0)
        let titled = record("/p/blog-titled", seen: 0)
        let gone = record("/p/blog-gone", seen: 0)
        let older = record("/p/blog-a", seen: -500)
        let newer = record("/p/blog-b", seen: -10)

        let ranked = ProjectSuggestions.rank(
            records: [open, titled, gone, older, newer],
            text: "blog",
            openKeys: [open.id],
            windows: [window(1, bundle: ghostty, title: "…/p/blog-titled")],
            exists: { $0 != gone.path }
        )

        XCTAssertEqual(ranked.map(\.path), ["/p/blog-b", "/p/blog-a"])
    }

    func testHistoryCountsAProjectOncePerMinuteTracksOpenOnesAndForgetsTheOldestAtCapacity() {
        let (_, history, _) = temporaryStores()
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let one = DetectedProject(root: "/p/one", cwd: "/p/one")

        history.ingest([(ghostty, "Ghostty", [one])], now: start)
        history.ingest([(ghostty, "Ghostty", [one])], now: start.addingTimeInterval(10))
        XCTAssertEqual(history.records.first?.seenCount, 1)
        history.ingest([(ghostty, "Ghostty", [one])], now: start.addingTimeInterval(90))
        XCTAssertEqual(history.records.first?.seenCount, 2)
        XCTAssertEqual(history.openKeys, [ProjectRecord.key(bundleID: ghostty, path: "/p/one")])

        history.ingest([], now: start.addingTimeInterval(100))
        XCTAssertTrue(history.openKeys.isEmpty)
        XCTAssertEqual(history.records.count, 1)

        for index in 0..<(ProjectHistory.capacity + 5) {
            let project = DetectedProject(root: "/p/many-\(index)", cwd: "/p/many-\(index)")
            history.ingest([(ghostty, "Ghostty", [project])], now: start.addingTimeInterval(200 + Double(index) * 90))
        }
        XCTAssertEqual(history.records.count, ProjectHistory.capacity)
        XCTAssertFalse(history.records.contains { $0.path == "/p/one" })
    }

    func testNamingTheSelectedWindowSavesItUnderEveryTypedNameAndTheNameThenResolves() {
        let (store, _, _) = temporaryStores()
        let model = SwitchModel()
        var captureEnded = 0
        model.beginTextCapture = { true }
        model.endTextCapture = { captureEnded += 1 }
        let figma = window(7, bundle: "com.test.figma", title: "Design", app: "Figma")
        model.visible = true
        model.windows = [figma]
        model.selected = 0

        model.beginNaming()
        XCTAssertEqual(model.naming?.draft.kind, .app)
        for c in "fig" { model.namingInput(.character(c)) }
        model.namingInput(.commit)
        model.namingInput(.character("1"))
        XCTAssertNotNil(model.naming?.note)
        for c in "d e" { model.namingInput(.character(c)) }
        model.namingInput(.character(","))
        XCTAssertEqual(model.naming?.names, ["fig", "d e"])
        model.namingInput(.commit)

        XCTAssertNil(model.naming)
        XCTAssertEqual(captureEnded, 1)
        XCTAssertEqual(store.match(name: "d e")?.bundleID, "com.test.figma")
        XCTAssertTrue(model.savedToast?.contains("fig") == true)

        model.filterText = "fig"
        XCTAssertEqual(model.launcherHit?.action, .focusWindow(figma))
        model.filterText = "figm"
        XCTAssertNil(model.launcherHit)
    }

    func testEscapeLeavesNamingWithoutSavingAnything() {
        let (store, _, _) = temporaryStores()
        let model = SwitchModel()
        var captureEnded = 0
        model.beginTextCapture = { true }
        model.endTextCapture = { captureEnded += 1 }
        model.visible = true
        model.windows = [window(7, bundle: "com.test.figma", title: "Design", app: "Figma")]
        model.selected = 0

        model.beginNaming()
        model.namingInput(.character("x"))
        model.namingInput(.escape)

        XCTAssertNil(model.naming)
        XCTAssertEqual(captureEnded, 1)
        XCTAssertTrue(store.windows.isEmpty)
    }

    func testNamingNeverStartsWhenKeyCaptureIsRefused() {
        _ = temporaryStores()
        let model = SwitchModel()
        model.beginTextCapture = { false }
        model.visible = true
        model.windows = [window(7, bundle: "com.test.figma", title: "Design", app: "Figma")]
        model.selected = 0

        model.beginNaming()

        XCTAssertNil(model.naming)
    }

    func testTheGhosttyScriptEscapesTheFolderAndNewInstanceTerminalsGetTheirFlag() {
        XCTAssertTrue(GhosttyWindows.newWindowScript(path: "/tmp/a\"b").contains("\"/tmp/a\\\"b\""))
        XCTAssertEqual(ProjectOpener.newInstanceArguments(bundleID: "org.alacritty", path: "/p"), ["--working-directory", "/p"])
        XCTAssertEqual(ProjectOpener.newInstanceArguments(bundleID: "net.kovidgoyal.kitty", path: "/p"), ["--directory", "/p"])
        XCTAssertNil(ProjectOpener.newInstanceArguments(bundleID: ghostty, path: "/p"))
    }
}
