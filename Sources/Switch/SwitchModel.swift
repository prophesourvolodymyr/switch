import AppKit
import SwiftUI

@MainActor
final class SwitchModel: ObservableObject {
    @Published var windows: [WindowInfo] = [] { didSet { refilter(); refreshLauncherState() } }
    @Published var selected: Int = 0 { didSet { announceSelection(); selectionDidChange() } }
    @Published var mode: HotkeyManager.Mode = .allWindows
    @Published var visible: Bool = false { didSet { if visible && !oldValue { announcedID = nil; announceSelection() } } }
    @Published var thumbnails: [CGWindowID: NSImage] = [:]
    @Published var browserTabs: [BrowserTab] = [] { didSet { rearrangeBrowserTabs(); refreshLauncherState() } }
    var arrangedBrowserTabs: [BrowserTab] = []
    /// Bundle ID to the badge on that app's Dock icon, read once per arm (#92).
    @Published var dockBadges: [String: String] = [:]
    @Published var filterText: String = "" { didSet { refilter(); filterDidChange() } }
    /// `windows` narrowed and ranked by `filterText`. Stored: the view reads it several times per pass.
    private(set) var filteredWindows: [WindowInfo] = []
    private(set) var sections: [PickerSection] = []
    var sectionKeys: [CGWindowID: PickerSectionKey] = [:]
    var sectionOrder: [PickerSectionKey] = []
    @Published var searchBarReserved = false
    var searchReserveWork: DispatchWorkItem?
    @Published var panelSize = CGSize(width: 880, height: 560)
    /// Effective sticky for this invocation: global pref or a dedicated sticky binding (#131).
    @Published var stickySession = false
    @Published var launcherHit: LauncherHit?
    @Published var suggestions: [ProjectRecord] = []
    @Published var suggestionSelected = 0
    @Published var naming: NamingSession?
    @Published var savedToast: String?
    var savedToastWork: DispatchWorkItem?
    var selectedCardFrame: CGRect?
    var launcherHitDismissedFor: String?
    var browserTabsFresh = false
    var beginTextCapture: (() -> Bool)?
    var endTextCapture: (() -> Void)?

    enum Zone { case windows, launcher, tabs }
    @Published var zone: Zone = .windows
    @Published var launcherSelected = 0
    @Published var launcherApps: [LauncherApp] = []
    @Published var mainSize = CGSize(width: 880, height: 560)

    var showsLauncher: Bool { !launcherApps.isEmpty }

    var currentWindow: WindowInfo? {
        filteredWindows.indices.contains(selected) ? filteredWindows[selected] : nil
    }

    @Published private(set) var widgetActive = false
    private var widgetTimer: Timer?
    @Published var levelTabs: [PickerTab] = []
    @Published var tabSelected = 0
    @Published var tabsLoading = false
    @Published var previewing = false
    var tabIndex: [CGWindowID: [AppTab]] = [:]
    var tabTask: Task<Void, Never>?
    var tabIndexTask: Task<Void, Never>?
    var previewHoverTask: Task<Void, Never>?
    var previewRefreshTask: Task<Void, Never>?
    var onShowPreview: ((WindowInfo) -> Bool)?
    var onHidePreview: (() -> Void)?
    var onPreviewActiveChanged: ((Bool) -> Void)?
    var gridCache: [Int: PickerGridLayout] = [:]
    @Published var tabWidgetActive = false
    @Published var tabCards: [TabCard] = [] { didSet { refilterTabCards() } }
    @Published var tabCardSelected = 0
    @Published var tabWidgetLoading = false
    var filteredTabCards: [TabCard] = []
    var tabCardSections: [PickerSection] = []
    var tabWidgetTask: Task<Void, Never>?
    var tabWidgetPreselect = false
    var tabWidgetFetching = false
    var tabWidgetAwaitingBrowser = false
    var tabGridCache: [Int: PickerGridLayout] = [:]
    private var currentSpaceOnly = false
    /// Picker display in CGWindow coordinates, captured at arm. Nil when the display filter is off.
    private var armDisplayFrame: CGRect?
    var armFrontWindowID: CGWindowID?
    private var armReverse = false
    /// Each listed window's position in the snapshot's z-order, for ranking unstamped windows by recency.
    private var zOrder: [CGWindowID: Int] = [:]

    /// Set by AppDelegate so the view can request a commit + window dismiss from a click or a direct pick.
    var commitAndDismiss: (() -> Void)?
    /// Set by AppDelegate so the model can request a dismiss after a close empties the list, or after hiding an app.
    var cancelAndDismiss: (() -> Void)?

    private var refreshTimer: Timer?
    private var maintenanceTokens: [NSObjectProtocol] = []
    private var maintenanceWork: DispatchWorkItem?
    private var lastMaintenance = Date.distantPast
    private var lastBrowserRefresh = Date.distantPast
    var armGeneration = 0
    var armFrontmostPID: pid_t?
    var armFrontmostBundleID: String?
    private var armSelfHadKeyWindow = false
    private var quitPIDs: Set<pid_t> = []
    private var thumbnailTask: Task<Void, Never>?
    var pointerWindowID: CGWindowID?

    #if DEBUG
    init() {
        for (q, t) in [("memo", "メモ"), ("weixin", "微信"), ("cafe", "Café"), ("sa", "Safari")] {
            assert(Self.fuzzyScore(pattern: Self.norm(q), target: Self.norm(t)) != nil, "\(q) should match \(t)")
        }
    }
    #endif

    private func refilter() {
        let q = Self.norm(filterText)
        guard !q.isEmpty else {
            filteredWindows = windows
            let grouped = !sectionKeys.isEmpty && mode != .spaces && !SwitchPreferences.shared.widgetMode
            sections = grouped ? PickerSections.grouped(windows, keys: sectionKeys, order: sectionOrder) : []
            return
        }
        sections = []
        let scored: [(WindowInfo, Bool, Int)] = windows.compactMap { w in
            if let a = Self.fuzzyScore(pattern: q, target: Self.norm(w.appName)) { return (w, true, a) }
            let title = Self.fuzzyScore(pattern: q, target: Self.norm(w.title))
            let space = Self.fuzzyScore(pattern: q, target: Self.norm(w.spaceLabel ?? ""))
            return [title, space].compactMap { $0 }.max().map { (w, false, $0) }
        }
        // App-name matches before title-only ones, each by its own score; titles change, app names are muscle memory (#205).
        filteredWindows = scored.sorted { $0.1 != $1.1 ? $0.1 : $0.2 > $1.2 }.map { $0.0 }
    }

    var filteredBrowserTabs: [BrowserTab] {
        let q = filterText.lowercased()
        guard !q.isEmpty else { return browserTabs }
        let scored: [(BrowserTab, Int)] = browserTabs.compactMap { tab in
            guard let score = Self.fuzzyScore(pattern: q, target: tab.searchText) else { return nil }
            return (tab, score)
        }
        return scored.sorted { $0.1 > $1.1 }.map { $0.0 }
    }

    /// The filter arrives as layout characters, so no IME composes it (#89). Romanize both sides instead:
    /// "memo" finds メモ, "weixin" finds 微信, "cafe" finds Café. Kanji romanize with Mandarin readings.
    static func norm(_ s: String) -> String {
        (s.applyingTransform(.toLatin, reverse: false) ?? s)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// Shared with the panel sizer: the widget keeps its typed filter in a header inside the base; the picker shows a search bar below it.
    var showsHeader: Bool { !filterText.isEmpty && SwitchPreferences.shared.widgetMode }

    var showsSearchBar: Bool { !filterText.isEmpty && !SwitchPreferences.shared.widgetMode }

    // The panel never takes focus, so VoiceOver's cursor never reaches it: speak the selection instead.
    // Once per window: the refresh timer reassigns the same selection.
    private var announcedID: CGWindowID?
    private func announceSelection() {
        guard visible, !tabWidgetActive, NSWorkspace.shared.isVoiceOverEnabled, let w = selectedWindow, w.id != announcedID else { return }
        announcedID = w.id
        let text = [w.appName, w.title, w.badgeText?.lowercased()].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    var selectedWindow: WindowInfo? {
        let list = filteredWindows
        return list.indices.contains(selected) ? list[selected] : nil
    }

    static func fuzzyScore(pattern: String, target: String) -> Int? {
        let pat = Array(pattern)
        let tgt = Array(target)
        var score = 0
        var patIdx = 0
        var lastMatch = -1
        for (i, c) in tgt.enumerated() {
            guard patIdx < pat.count else { break }
            if c == pat[patIdx] {
                score += 1
                if lastMatch == i - 1 { score += 5 }
                if i == 0 || !tgt[i - 1].isLetter { score += 3 }
                lastMatch = i
                patIdx += 1
            }
        }
        return patIdx == pat.count ? score : nil
    }

    func arm(_ style: HotkeyManager.ArmStyle) {
        armGeneration &+= 1
        let gen = armGeneration
        self.mode = style.mode
        stickySession = style.sticky
        currentSpaceOnly = style.currentSpaceOnly
        let displayScoped = style.currentDisplayOnly
            || (SwitchPreferences.shared.currentDisplayOnly && NSScreen.screens.count > 1)
        armDisplayFrame = displayScoped ? SwitcherWindow.pickerScreen().map(Self.cgFrame) : nil
        armReverse = style.reverse
        quitPIDs.removeAll()
        naming = nil
        launcherHit = nil
        launcherHitDismissedFor = nil
        suggestions = []
        suggestionSelected = 0
        filterText = ""
        resetSearchReserve()
        zone = .windows
        launcherSelected = 0
        launcherApps = LauncherCatalog.apps(for: SwitchPreferences.shared.launcherBundleIDs)
        resetTabs()
        resetTabWidget()
        let runningBrowsers = BrowserTabs.runningBundleIDs()
        browserTabs = browserTabs.filter { runningBrowsers.contains($0.bundleID) }
        refreshBrowserTabs(for: gen, force: style.tabs)
        pointerWindowID = nil
        let frontApp = NSWorkspace.shared.frontmostApplication
        armFrontmostPID = frontApp?.processIdentifier
        armFrontmostBundleID = frontApp?.bundleIdentifier
        armSelfHadKeyWindow = NSApp.keyWindow.map { !($0 is SwitcherWindow) } ?? false
        tabWidgetActive = style.tabs
        tabWidgetPreselect = style.tabs
        tabWidgetLoading = style.tabs
        tabWidgetAwaitingBrowser = style.tabs && BrowserTabs.handles(bundleID: armFrontmostBundleID)
        if let snap = WindowStore.shared.current {
            apply(snapshot: snap, initial: true)
        } else {
            windows = []
            selected = 0
        }
        visible = true
        WindowStore.shared.refresh { [weak self] snap in
            guard let self, self.armGeneration == gen, self.visible else { return }
            self.apply(snapshot: snap, initial: self.windows.isEmpty)
        }
        startRefreshTimer()
        guard SwitchPreferences.shared.showDockBadges else { dockBadges = [:]; return }
        DispatchQueue.global(qos: .userInitiated).async {
            let badges = WindowEnumerator.dockBadges()
            Task { @MainActor [weak self] in
                guard let self, self.armGeneration == gen, self.dockBadges != badges else { return }
                self.dockBadges = badges
            }
        }
    }

    private func apply(snapshot: WindowStore.Snapshot, initial: Bool) {
        let previousSelectedID = initial ? nil : selectedWindow?.id
        zOrder = Dictionary(snapshot.windows.allWindows.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })

        let final: [WindowInfo]
        var keys: [CGWindowID: PickerSectionKey] = [:]
        var order: [PickerSectionKey] = []
        if mode == .spaces {
            let active = Int(CGSGetActiveSpace(CGSMainConnectionID()))
            final = snapshot.windows.spaceRepresentatives.map { rep in
                var out = rep
                out.isCrossSpace = out.spaceID != active
                return out
            }
        } else {
            let arranged = arrange(buildWindowList(from: snapshot.windows))
            final = arranged.windows
            keys = arranged.keys
            order = arranged.order
        }
        let changed = final != windows || keys != sectionKeys || order != sectionOrder
        if changed {
            sectionOrder = order
            sectionKeys = keys
            windows = final
            let liveIDs = Set(final.map(\.id))
            if thumbnails.keys.contains(where: { !liveIDs.contains($0) }) {
                thumbnails = thumbnails.filter { liveIDs.contains($0.key) }
            }
        }

        if initial {
            warmAXElements(for: final)
            // The front app's newest window, listed or not: one opened since the last sweep is the real front.
            // Other apps' stamps don't count: an accessory panel (Raycast) or a background window isn't where the user is.
            let front = armFrontmostPID
            // An unlisted alert, panel or overlay of the front app isn't one: its listed parent is the front.
            let listed = Set(snapshot.windows.allWindows.map(\.id))
            armFrontWindowID = WindowMRU.mostRecentID.flatMap { id in
                Self.cgInfo(of: id).flatMap { $0.pid == front && ($0.listable || listed.contains(id)) ? id : nil }
            }
                ?? front.flatMap { p in WindowMRU.mostRecent(in: snapshot.windows.allWindows.filter { $0.pid == p }) }?.id
                // Unstamped front-app windows, hosted ones too for Steam's helper (#206); a windowless front app leaves it nil.
                ?? snapshot.windows.activeSpace.first { front == nil || $0.pid == front || ($0.isHosted && $0.bundleID == armFrontmostBundleID) }?.id
            if mode == .spaces {
                let reps = filteredWindows
                if let current = reps.firstIndex(where: { !$0.isCrossSpace }), reps.count > 1 {
                    selected = (current + 1) % reps.count
                } else {
                    selected = 0
                }
            } else {
                // Own windows aren't listed, so with Switch frontmost the most recent listed window is already the previous one.
                // Only treat Switch as frontmost when it genuinely owns a visible key window (Settings/About/
                // onboarding); the picker panel never counts, so keyWindow != nil rules out the stale
                // "still frontmost after closing a window" state behind #90.
                let list = filteredWindows
                selected = (stickySession || selfFront) ? mruIndex(in: list, skipping: nil) ?? 0
                    : armReverse ? max(list.count - 1, 0)
                    : mruIndex(in: list, skipping: armFrontWindowID) ?? 0
            }
        } else if changed {
            let list = filteredWindows
            if let previousSelectedID, let idx = list.firstIndex(where: { $0.id == previousSelectedID }) {
                selected = idx
            } else if selected >= list.count {
                selected = max(list.count - 1, 0)
            }
        }

        if tabWidgetActive && (changed || initial) { tabWidgetWindowsChanged() }
        if initial && !tabWidgetActive { learnFrontTabs() }

        thumbnailTask?.cancel()
        guard visible || initial else {
            thumbnailTask = nil
            return
        }
        let lite = SwitchPreferences.shared.lite
        let thumbTargets = Array(Self.captureOrder(final.filter { !$0.isWindowless }).prefix(lite ? 12 : Int.max))
        let gen = armGeneration
        // No purge here: a current-app or Spaces list would drop every other window's thumbnail; the maintenance pass purges.
        thumbnailTask = Task {
            await fetchThumbnails(for: thumbTargets, force: false)
            guard !initial, !lite, armGeneration == gen, visible else { return }
            await fetchThumbnails(for: refreshTargets(), force: true, batch: true)
        }
    }

    // FocusTracker keeps WindowMRU current across all focus events (Switch-driven
    // and external clicks). MRU-sort active-Space too so that when an Arc window
    // is raised, all OTHER Arc windows don't cluster ahead of the previously-focused
    // window from a different app. CGWindowList z-order groups windows by app
    // when any one is raised, which is the wrong signal for a window switcher.
    private func buildWindowList(from full: WindowEnumerator.FullSnapshot) -> [WindowInfo] {
        var active = full.activeSpace
        var cross = full.crossSpace
        func drop(where rejected: (WindowInfo) -> Bool) {
            active.removeAll(where: rejected)
            cross.removeAll(where: rejected)
        }
        drop { quitPIDs.contains($0.pid) }
        if SwitchPreferences.shared.hideMinimizedWindows {
            drop { $0.isMinimized || $0.isHidden }
        }
        let exclusions = SwitchPreferences.shared.titleExclusions.map { $0.lowercased() }
        if !exclusions.isEmpty {
            // Untitled windows match the app name the row shows: off-Space windows AX doesn't list (#210).
            // Titled windows match the title only, so existing entries never hide a whole app.
            drop { w in
                let t = w.title.lowercased(), a = w.appName.lowercased()
                return exclusions.contains { t.isEmpty ? a.contains($0) : t.contains($0) }
            }
        }
        if mode == .currentApp, let f = armFrontmostPID {
            // Hosted windows by bundle: Steam's belong to its helper's pid (#206). Other copies of the app stay out.
            drop { $0.pid != f && !($0.isHosted && $0.bundleID == armFrontmostBundleID) }
        }
        if !SwitchPreferences.shared.showCrossSpace || currentSpaceOnly {
            cross = cross.filter { !$0.isCrossSpace }
        }
        if let display = armDisplayFrame {
            drop { !display.contains(CGPoint(x: $0.bounds.midX, y: $0.bounds.midY)) }
        }
        let activeFront = WindowMRU.mostRecent(in: active) ?? active.first
        // Right after a cross-Space switch the cached snapshot still lists the
        // focused window as cross-Space; pin the frontmost app's MRU window from
        // either list so rows don't reshuffle under the selection when the fresh
        // sweep lands.
        let appFront = armFrontmostPID.flatMap { p in WindowMRU.mostRecent(in: (active + cross).filter { $0.pid == p }) }
        let ws: [WindowInfo]
        if SwitchPreferences.shared.staticOrder {
            let order = SwitchPreferences.shared.appOrder
            let rank: (String) -> Int = { order.firstIndex(of: $0) ?? Int.max }
            let stable: (WindowInfo, WindowInfo) -> Bool = {
                let ra = rank($0.appName), rb = rank($1.appName)
                if ra != rb { return ra < rb }
                if $0.appName.lowercased() != $1.appName.lowercased() {
                    return $0.appName.lowercased() < $1.appName.lowercased()
                }
                return $0.id < $1.id
            }
            ws = active.sorted(by: stable) + cross.sorted(by: stable)
        } else if SwitchPreferences.shared.mruMixSpaces {
            ws = WindowMRU.sorted(active + cross, frontmost: appFront ?? activeFront)
        } else if var front = appFront, front.isCrossSpace, let i = cross.firstIndex(of: front),
                  WindowEnumerator.isOnCurrentSpace(front.id) {
            // Same stale snapshot, unmixed: the focused window leads the current Space's rows.
            // Live check: a frontmost app whose only window really is elsewhere stays cross-Space.
            cross.remove(at: i)
            front.isCrossSpace = false
            ws = WindowMRU.sorted(active, frontmost: front) + WindowMRU.sorted(cross, frontmost: nil)
        } else {
            ws = WindowMRU.sorted(active, frontmost: activeFront) + WindowMRU.sorted(cross, frontmost: nil)
        }
        var final = tabWidgetActive ? ws.filter(isTabWidgetCandidate) : ws
        if SwitchPreferences.shared.includeWindowlessApps && mode == .allWindows && armDisplayFrame == nil && !tabWidgetActive {
            let switchablePIDs = full.allPIDs
            // Steam's windows are listed under its helper's pid (#206). Only such hosted
            // bundles count, so a second, windowless instance of an app still shows.
            let switchableBundles = Set(full.allWindows.filter(\.isHosted).compactMap(\.bundleID))
            let ownBundle = Bundle.main.bundleIdentifier
            let blacklist = SwitchPreferences.shared.blacklist
            let included = SwitchPreferences.shared.includedAppNames
            let extras = NSWorkspace.shared.runningApplications
                .filter {
                    // Included names admit menu-bar apps, never faceless agents (.prohibited).
                    ($0.activationPolicy == .regular
                        || ($0.activationPolicy == .accessory && SwitchPreferences.isIncluded($0.localizedName ?? "", in: included)))
                        && !switchablePIDs.contains($0.processIdentifier)
                        && $0.bundleIdentifier.map(switchableBundles.contains) != true
                        && $0.bundleIdentifier != ownBundle
                        && $0.bundleIdentifier.map(blacklist.contains) != true
                }
                .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
                .map { app in
                    WindowInfo(
                        id: CGWindowID(0xF0000000) | CGWindowID(UInt32(bitPattern: Int32(app.processIdentifier))),
                        pid: app.processIdentifier,
                        appName: app.localizedName ?? "",
                        bounds: .zero,
                        title: "",
                        isWindowless: true,
                        bundleID: app.bundleIdentifier
                    )
                }
            final += extras
        }
        let pinned = SwitchPreferences.shared.pinnedBundleIDs
        if !pinned.isEmpty {
            final.sort { $0.isPinned(in: pinned) && !$1.isPinned(in: pinned) }
        }
        return final
    }

    private func arrange(_ list: [WindowInfo]) -> PickerGrouping.Result {
        let prefs = SwitchPreferences.shared
        guard prefs.groupByWorkspace, !prefs.staticOrder, !prefs.widgetMode, !tabWidgetActive, mode != .spaces else {
            return PickerGrouping.Result(windows: list, keys: [:])
        }
        let metadata = WindowEnumerator.spaceMetadata(cid: CGSMainConnectionID())
        let spaces = PickerGrouping.Spaces(currentIDs: metadata.currentSpaces, order: metadata.order, labels: metadata.labels)
        return PickerGrouping.arrange(list, recentCount: prefs.recentWindowCount, spaces: spaces)
    }

    func closeSelected() {
        guard !tabWidgetActive else { return }
        selectedWindow.map(close)
    }

    // Only this window, never a sibling. If no AX element resolves (cross-Space
    // Chromium, a windowless row), do nothing and keep the row.
    func close(_ target: WindowInfo) {
        guard mode != .spaces, AXHelpers.press(kAXCloseButtonAttribute, of: target) else { return }
        removeFromPicker { $0.id == target.id }
    }

    func closeWindow(withWindowID id: CGWindowID) {
        windows.first { $0.id == id }.map(close)
    }

    private func removeFromPicker(_ shouldRemove: (WindowInfo) -> Bool) {
        let selectedID = selectedWindow?.id
        windows.removeAll(where: shouldRemove)
        let liveIDs = Set(windows.map { $0.id })
        thumbnails = thumbnails.filter { liveIDs.contains($0.key) }
        let remaining = filteredWindows
        if remaining.isEmpty {
            cancelAndDismiss?()
            return
        }
        // Click only: closing another tile from under the pointer must not slide the selection onto its neighbour.
        if SwitchPreferences.shared.clickOnly, let idx = remaining.firstIndex(where: { $0.id == selectedID }) {
            selected = idx
        } else if selected >= remaining.count {
            selected = remaining.count - 1
        }
    }

    private func startRefreshTimer() {
        refreshTimer?.invalidate()
        let interval: TimeInterval = SwitchPreferences.shared.lite ? 4 : 1.5
        refreshTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                guard SwitchPreferences.shared.capturesWindows else { return }
                let ws = self.refreshTargets()
                guard !ws.isEmpty, self.visible else { return }
                await self.fetchThumbnails(for: ws, force: self.mode != .spaces, batch: true)
            }
        }
    }

    private func warmAXElements(for list: [WindowInfo]) {
        let missing = Dictionary(grouping: list.filter { $0.isCrossSpace && !$0.isWindowless && AXWindowCache.element(for: $0.id) == nil }, by: \.pid)
        guard !missing.isEmpty else { return }
        DispatchQueue.global(qos: .utility).async {
            for (pid, windows) in missing {
                AXHelpers.warmWindows(pid: pid, wids: Set(windows.map(\.id)), budget: 1.2)
            }
        }
    }

    func startMaintenance() {
        guard maintenanceTokens.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        let names: [NSNotification.Name] = [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.activeSpaceDidChangeNotification,
        ]
        maintenanceTokens = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleMaintenance() }
            }
        }
    }

    private func scheduleMaintenance() {
        guard maintenanceWork == nil, !visible else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.maintenanceWork = nil
                let gap: TimeInterval = SwitchPreferences.shared.lite ? 60 : 20
                guard !self.visible, Date().timeIntervalSince(self.lastMaintenance) >= gap else { return }
                self.lastMaintenance = Date()
                self.pruneDeadWindows()
            }
        }
        maintenanceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    private static let liveRefreshLimit = 10

    private static var displayIsActive: Bool {
        guard CGDisplayIsAsleep(CGMainDisplayID()) == 0 else { return false }
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return (session?["CGSSessionScreenIsLocked"] as? Bool) != true
    }

    private func refreshTargets() -> [WindowInfo] {
        let skip = previewing ? currentWindow?.id : nil
        let list = filteredWindows.filter { !$0.isWindowless && $0.id != skip }
        guard list.count > Self.liveRefreshLimit else { return list }
        let start = min(max(selected - Self.liveRefreshLimit / 2, 0), list.count - Self.liveRefreshLimit)
        return Array(list[start..<(start + Self.liveRefreshLimit)])
    }

    private func pruneDeadWindows() {
        guard Self.displayIsActive else { return }
        let started = Date()
        WindowStore.shared.refresh { snap in
            let liveIDs = Set(snap.windows.allWindows.map { $0.id })
            // By the live CG list, not the snapshot: a window one sweep skips keeps its MRU place.
            Task.detached(priority: .utility) {
                WindowMRU.purge(keeping: AXWindowCache.purgeDead(), since: started)
            }
            TabImageCache.shared.purge(keepingOwners: TabImageCache.runningOwners())
            Task { await WindowSnapshotter.shared.purge(keeping: liveIDs) }
        }
    }

    /// Where Shift's step moved the selection from and to, so a chord like ⇧⌘W can take it back (#199).
    /// Window ids, not indices, so a list change in between (a removed window) can't restore a stale slot.
    private var shiftStep: (from: WindowInfo.ID, to: WindowInfo.ID)?

    func shiftStepBack() {
        guard !tabWidgetActive else { return advance(reverse: true) }
        let list = filteredWindows
        guard list.indices.contains(selected) else { return advance(reverse: true) }
        let from = list[selected].id
        advance(reverse: true)
        shiftStep = (from, list[selected].id)
    }

    /// Only if nothing (hover, arrows) moved the selection since, or the chord would hit a neighbor.
    func undoShiftStep() {
        defer { shiftStep = nil }
        guard !tabWidgetActive, naming == nil else { return }
        let list = filteredWindows
        guard let step = shiftStep, list.indices.contains(selected), list[selected].id == step.to,
              let from = list.firstIndex(where: { $0.id == step.from }) else { return }
        selected = from
    }

    /// Taps wrap around; a held key (clamp) stops at the first and last window like native ⌘Tab (#200).
    func advance(reverse: Bool, clamp: Bool = false) {
        guard naming == nil else { return }
        dismissLauncherHit()
        if tabWidgetActive {
            advanceTabCard(reverse: reverse, clamp: clamp)
            return
        }
        if zone == .tabs {
            moveTab(reverse ? -1 : 1, wrap: !clamp)
            return
        }
        if zone == .launcher {
            moveLauncher(reverse ? -1 : 1, wrap: !clamp)
            return
        }
        if movesSuggestions {
            moveSuggestion(reverse ? -1 : 1)
            return
        }
        let list = filteredWindows
        guard !list.isEmpty else { return }
        let n = list.count
        if clamp {
            selected = reverse ? max(selected - 1, 0) : min(selected + 1, n - 1)
        } else {
            selected = reverse ? (selected - 1 + n) % n : (selected + 1) % n
        }
    }

    func navigate(direction: HotkeyManager.Direction) {
        dismissLauncherHit()
        if tabWidgetActive {
            navigateTabCards(direction)
            return
        }
        if zone == .tabs {
            navigateTabs(direction)
            return
        }
        if zone == .launcher {
            switch direction {
            case .left: moveLauncher(-1)
            case .right: moveLauncher(1)
            case .up: zone = .windows
            case .down: break
            }
            return
        }
        if movesSuggestions {
            switch direction {
            case .left, .up: moveSuggestion(-1)
            case .right, .down: moveSuggestion(1)
            }
            return
        }
        let list = filteredWindows
        guard !list.isEmpty else { return }
        let n = list.count
        let prefs = SwitchPreferences.shared
        let flat = prefs.listLayout || mode == .spaces || prefs.pickerStyle == .headless
        if !flat {
            navigateGrid(direction, count: n)
            return
        }
        switch direction {
        case .left, .up: selected = (selected - 1 + n) % n
        case .right, .down: selected = (selected + 1) % n
        }
    }

    func pickIndex(_ index: Int) {
        if tabWidgetActive {
            pickTabCard(index)
            return
        }
        if movesSuggestions {
            guard suggestions.indices.contains(index) else { return }
            suggestionSelected = index
            commitAndDismiss?()
            return
        }
        guard filteredWindows.indices.contains(index) else { return }
        selected = index
        commitAndDismiss?()
    }

    func selectIndex(_ index: Int) {
        if tabWidgetActive {
            tabCardSelected = min(max(index, 0), max(filteredTabCards.count - 1, 0))
            return
        }
        guard filteredWindows.indices.contains(index) else { return }
        selected = index
    }

    func closeSelectedApp() {
        guard !tabWidgetActive else { return }
        if let target = selectedWindow { quit(target) }
    }

    func quit(_ target: WindowInfo) {
        guard mode != .spaces else { return }
        AppCloser.close(target)
        quitPIDs.insert(target.pid)
        removeFromPicker { $0.pid == target.pid }
    }


    func hideSelected() {
        guard !tabWidgetActive, mode != .spaces, let target = selectedWindow else { return }
        if let app = NSRunningApplication(processIdentifier: target.pid) {
            app.hide()
        }
        cancelAndDismiss?()
    }

    func appendFilter(_ char: Character) {
        filterText.append(char)
        selected = 0
        tabCardSelected = 0
        suggestionSelected = 0
    }

    func backspaceFilter() {
        guard !filterText.isEmpty else { return }
        filterText.removeLast()
        selected = 0
        tabCardSelected = 0
        suggestionSelected = 0
    }

    private var selfFront: Bool {
        armFrontmostPID == ProcessInfo.processInfo.processIdentifier && armSelfHadKeyWindow
    }

    /// The most recently used listed window other than `skip`, by id: pinned apps and static order
    /// mean list position says nothing about recency. Unless Spaces are mixed, the current Space wins, like the list.
    private func mruIndex(in list: [WindowInfo], skipping skip: CGWindowID?) -> Int? {
        // Unstamped windows (all of them right after launch) fall back to z-order, not pinned or static position.
        let byZ = list.enumerated().sorted { (zOrder[$0.element.id] ?? Int.max, $0.offset) < (zOrder[$1.element.id] ?? Int.max, $1.offset) }.map(\.element)
        let order = WindowMRU.sorted(byZ, frontmost: nil).filter { $0.id != skip }
        // Only visible windows lead; hidden, minimized and cross-Space ones share the next block, windowless apps come last.
        let target = SwitchPreferences.shared.mruMixSpaces ? order.first
            : order.first { !$0.isCrossSpace && !$0.isHidden && !$0.isMinimized && !$0.isWindowless } ?? order.first
        return target.flatMap { t in list.firstIndex { $0.id == t.id } }
    }

    // listable: a layer-0 window the enumerator would list once it sweeps (100×80 if titled, else 400×300).
    private static func cgInfo(of id: CGWindowID) -> (pid: pid_t, listable: Bool)? {
        guard let d = (CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]])?.first,
              let pid = d[kCGWindowOwnerPID as String] as? pid_t else { return nil }
        let bounds = (d[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } ?? .zero
        let min: CGSize = (d[kCGWindowName as String] as? String ?? "").isEmpty ? CGSize(width: 400, height: 300) : CGSize(width: 100, height: 80)
        return (pid, d[kCGWindowLayer as String] as? Int == 0 && bounds.width >= min.width && bounds.height >= min.height)
    }

    // kCGWindowBounds has its origin at the top-left of the primary display; NSScreen at the bottom-left.
    private static func cgFrame(_ screen: NSScreen) -> CGRect {
        let f = screen.frame
        let primaryMaxY = NSScreen.screens.first?.frame.maxY ?? f.maxY
        return CGRect(x: f.minX, y: primaryMaxY - f.maxY, width: f.width, height: f.height)
    }

    func commit(stickyQuickTap: Bool = false) {
        if naming != nil {
            cancel()
            return
        }
        if let hit = launcherHit {
            runLauncher(hit)
            return
        }
        if movesSuggestions, suggestions.indices.contains(suggestionSelected) {
            LauncherOpener.open(suggestions[suggestionSelected])
            cancel()
            return
        }
        if tabWidgetActive {
            commitTabCard()
            return
        }
        if zone == .tabs {
            commitTab()
            return
        }
        if zone == .launcher, launcherApps.indices.contains(launcherSelected) {
            LauncherCatalog.launch(launcherApps[launcherSelected])
            cancel()
            return
        }
        let list = filteredWindows
        // Sticky preselects the current window, so a quick tap flips to the previous one instead (#96).
        if stickyQuickTap, mode != .spaces, !selfFront, let front = armFrontWindowID,
           selectedWindow?.id == front, let previous = mruIndex(in: list, skipping: front) {
            selected = previous
        }
        if list.indices.contains(selected) {
            WindowFocuser.focus(list[selected], bringHere: mode != .spaces)
            // Warm the cache once the Space transition settles so an immediate
            // re-invoke doesn't arm from a pre-switch snapshot (3s prewarm gap).
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                WindowStore.shared.refresh()
            }
        }
        cancel()
    }

    func activateBrowserTab(_ tab: BrowserTab) {
        DispatchQueue.global(qos: .userInitiated).async { BrowserTabs.activate(tab) }
        if let cancelAndDismiss { cancelAndDismiss() } else { cancel() }
    }

    func moveZone(down: Bool) {
        guard !tabWidgetActive else { return }
        if down {
            guard zone == .windows, showsLauncher else { return }
            zone = .launcher
            launcherSelected = min(launcherSelected, launcherApps.count - 1)
        } else if zone != .windows {
            zone = .windows
        }
    }

    func launch(_ app: LauncherApp) {
        LauncherCatalog.launch(app)
        if let cancelAndDismiss { cancelAndDismiss() } else { cancel() }
    }

    private func moveLauncher(_ step: Int, wrap: Bool = true) {
        let n = launcherApps.count
        guard n > 0 else { return }
        let next = launcherSelected + step
        launcherSelected = wrap ? (next + n) % n : min(max(next, 0), n - 1)
    }

    /// Never block arm(): osascript per browser takes hundreds of ms, and waiting on it pumps the run loop.
    private func refreshBrowserTabs(for gen: Int, force: Bool) {
        let minimum: TimeInterval = SwitchPreferences.shared.lite ? 10 : 3
        if !force, !browserTabs.isEmpty, Date().timeIntervalSince(lastBrowserRefresh) < minimum {
            browserTabsFresh = true
            return
        }
        browserTabsFresh = false
        lastBrowserRefresh = Date()
        BrowserTabs.refresh { [weak self] tabs in
            guard let self, self.armGeneration == gen, self.visible else { return }
            self.browserTabsFresh = true
            TabRecency.shared.observe(tabs)
            self.browserTabs = tabs
            self.refreshLevelTabs()
            self.browserTabsDidChange()
        }
    }

    func cancel() {
        zone = .windows
        launcherSelected = 0
        visible = false
        stopPreview()
        resetTabs()
        resetTabWidget()
        naming = nil
        endTextCapture?()
        launcherHit = nil
        launcherHitDismissedFor = nil
        suggestions = []
        filterText = ""
        refreshTimer?.invalidate()
        refreshTimer = nil
        thumbnailTask?.cancel()
        thumbnailTask = nil
        Task { await WindowSnapshotter.shared.cancelPending() }
        if widgetActive {
            selected = 0
            return
        }
        selected = -1
    }

    func beginWidgetSession(on screen: NSScreen?) {
        widgetActive = true
        mode = .allWindows
        currentSpaceOnly = false
        armDisplayFrame = (SwitchPreferences.shared.currentDisplayOnly && NSScreen.screens.count > 1)
            ? screen.map(Self.cgFrame) : nil
        refreshWidgetWindows()
        widgetTimer?.invalidate()
        widgetTimer = Timer.scheduledTimer(withTimeInterval: SwitchPreferences.shared.lite ? 6 : 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshWidgetWindows() }
        }
    }

    func endWidgetSession() {
        widgetActive = false
        widgetTimer?.invalidate()
        widgetTimer = nil
        guard !visible else { return }
        windows = []
        thumbnails = [:]
    }

    private func refreshWidgetWindows() {
        guard widgetActive, !visible else { return }
        let apps = LauncherCatalog.apps(for: SwitchPreferences.shared.launcherBundleIDs)
        if apps != launcherApps { launcherApps = apps }
        let gen = armGeneration
        WindowStore.shared.refresh { [weak self] snap in
            guard let self, self.widgetActive, !self.visible, self.armGeneration == gen else { return }
            self.apply(snapshot: snap, initial: false)
            if self.pointerWindowID == nil { self.selected = 0 }
        }
    }

    private static func captureOrder(_ list: [WindowInfo]) -> [WindowInfo] {
        let reachable = list.filter { !$0.isMinimized && !$0.isHidden && !$0.isCrossSpace }
        let rest = list.filter { $0.isMinimized || $0.isHidden || $0.isCrossSpace }
        return reachable + rest
    }

    private func fetchThumbnails(for windows: [WindowInfo], force: Bool, batch: Bool = false) async {
        let prefs = SwitchPreferences.shared
        guard prefs.capturesWindows else {
            thumbnails = [:]
            return
        }
        let side = prefs.effectiveCaptureResolution.maxSide
        var collected: [CGWindowID: NSImage] = [:]
        var lastFlush = Date.distantPast
        func flush() {
            guard !collected.isEmpty, visible, !Task.isCancelled else { return }
            thumbnails.merge(collected) { _, new in new }
            collected.removeAll(keepingCapacity: true)
            syncTabImages()
            lastFlush = Date()
        }
        await withTaskGroup(of: (CGWindowID, NSImage?).self) { group in
            for w in windows {
                group.addTask {
                    let img = await WindowSnapshotter.shared.snapshot(for: w.id, force: force, maxSide: side)
                    return (w.id, img)
                }
            }
            for await (id, img) in group {
                guard !Task.isCancelled else { return }
                guard let img, thumbnails[id] !== img else { continue }
                collected[id] = img
                if !batch, Date().timeIntervalSince(lastFlush) > 0.16 { flush() }
            }
        }
        flush()
    }
}
