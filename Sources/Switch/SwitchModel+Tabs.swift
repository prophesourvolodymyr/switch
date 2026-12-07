import AppKit

extension SwitchModel {
    var tabOrdering: TabOrdering {
        TabRecency.shared.ordering(pinned: SwitchPreferences.shared.pinnedTabs)
    }

    func rearrangeBrowserTabs() {
        arrangedBrowserTabs = tabOrdering.arrange(browserTabs)
    }

    var stripTabs: [PickerTab] {
        zone == .tabs || !filterText.isEmpty ? levelTabs : arrangedBrowserTabs.map(PickerTab.init(browser:))
    }

    var showsTabStrip: Bool {
        !tabWidgetActive && (zone == .tabs || !stripTabs.isEmpty)
    }

    var tabStripTitle: String {
        if !filterText.isEmpty { return "Tabs matching \"\(filterText)\"" }
        if zone == .tabs, let app = currentWindow?.appName { return "Tabs in \(app)" }
        return "Browser tabs"
    }

    func selectionDidChange() {
        if previewing { refreshPreview() }
        if zone == .tabs, filterText.isEmpty {
            loadTabsForSelection()
            refreshLevelTabs(resetSelection: true)
        }
    }

    func filterDidChange() {
        refilterTabCards()
        refreshLevelTabs()
        scheduleTabIndex()
        updateSearchReserve()
        refreshLauncherState()
    }

    func updateSearchReserve() {
        searchReserveWork?.cancel()
        searchReserveWork = nil
        if showsSearchBar {
            if !searchBarReserved { searchBarReserved = true }
            return
        }
        guard searchBarReserved else { return }
        guard !SwitchPreferences.shared.effectiveDisableAnimations, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            searchBarReserved = false
            return
        }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.searchBarReserved = false }
        }
        searchReserveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.34, execute: work)
    }

    func resetSearchReserve() {
        searchReserveWork?.cancel()
        searchReserveWork = nil
        if searchBarReserved { searchBarReserved = false }
    }

    func resetTabs() {
        tabTask?.cancel()
        tabIndexTask?.cancel()
        tabIndex = [:]
        if !levelTabs.isEmpty { levelTabs = [] }
        tabSelected = 0
        tabsLoading = false
        if zone == .tabs { zone = .windows }
    }

    func toggleTabLevel() {
        guard !tabWidgetActive, naming == nil else { return }
        if zone == .tabs {
            zone = .windows
            return
        }
        guard SwitchPreferences.shared.tabLevelEnabled, zone == .windows,
              currentWindow != nil || !filterText.isEmpty else { return }
        zone = .tabs
        if filterText.isEmpty { loadTabsForSelection() }
        refreshLevelTabs(resetSelection: true)
    }

    func refreshLevelTabs(resetSelection: Bool = false) {
        let query = Self.norm(filterText)
        var result: [PickerTab] = []
        if !query.isEmpty {
            var scored: [(PickerTab, Int)] = []
            for tab in browserTabs {
                if let score = Self.fuzzyScore(pattern: query, target: Self.norm(tab.searchText)) {
                    scored.append((PickerTab(browser: tab), score))
                }
            }
            for window in windows {
                guard let tabs = tabIndex[window.id] else { continue }
                for tab in tabs {
                    let haystack = Self.norm("\(window.appName) \(tab.title) \(tab.detail ?? "")")
                    if let score = Self.fuzzyScore(pattern: query, target: haystack) {
                        scored.append((PickerTab(app: tab, window: window), score))
                    }
                }
            }
            result = scored.sorted { $0.1 > $1.1 }.map(\.0)
        } else if zone == .tabs, let window = currentWindow {
            if BrowserTabs.handles(bundleID: window.bundleID) {
                result = arrangedBrowserTabs.filter { $0.bundleID == window.bundleID }.map(PickerTab.init(browser:))
            } else if let tabs = tabIndex[window.id] {
                result = tabs.map { PickerTab(app: $0, window: window) }
            }
        }
        if result != levelTabs { levelTabs = result }
        if resetSelection {
            tabSelected = result.firstIndex(where: \.isCurrent) ?? 0
        } else {
            tabSelected = min(tabSelected, max(result.count - 1, 0))
        }
    }

    func moveTab(_ step: Int, wrap: Bool = true) {
        let count = levelTabs.count
        guard count > 0 else { return }
        let next = tabSelected + step
        tabSelected = wrap ? (next + count) % count : min(max(next, 0), count - 1)
    }

    func navigateTabs(_ direction: HotkeyManager.Direction) {
        switch direction {
        case .left: moveTab(-1)
        case .right: moveTab(1)
        case .up: zone = .windows
        case .down: break
        }
    }

    func commitTab() {
        guard levelTabs.indices.contains(tabSelected) else {
            cancel()
            return
        }
        activate(levelTabs[tabSelected])
        cancel()
    }

    func activateTab(_ tab: PickerTab) {
        activate(tab)
        if let cancelAndDismiss { cancelAndDismiss() } else { cancel() }
    }

    func activate(_ tab: PickerTab) {
        switch tab.source {
        case .browser(let browserTab):
            TabRecency.shared.touch(browserTab)
            DispatchQueue.global(qos: .userInitiated).async { _ = BrowserTabs.activate(browserTab) }
        case .app(let appTab, let window):
            Self.focusAppTab(appTab, in: window)
        }
    }

    static func focusAppTab(_ appTab: AppTab, in window: WindowInfo) {
        _ = WindowFocuser.focus(window, bringHere: true)
        let pid = window.pid
        let bundleID = window.bundleID
        let windowID = window.id
        let crossSpace = window.isCrossSpace
        DispatchQueue.global(qos: .userInitiated).async {
            if crossSpace {
                let deadline = Date().addingTimeInterval(1.2)
                while !WindowEnumerator.isOnCurrentSpace(windowID), Date() < deadline {
                    Thread.sleep(forTimeInterval: 0.06)
                }
                Thread.sleep(forTimeInterval: 0.1)
            } else {
                Thread.sleep(forTimeInterval: 0.08)
            }
            _ = AppTabs.select(appTab, pid: pid, bundleID: bundleID, windowID: windowID)
        }
    }

    private func loadTabsForSelection() {
        tabTask?.cancel()
        guard let window = currentWindow, !window.isWindowless, !BrowserTabs.handles(bundleID: window.bundleID) else {
            tabsLoading = false
            return
        }
        if tabIndex[window.id] != nil {
            tabsLoading = false
            return
        }
        tabsLoading = true
        tabTask = Task { [weak self] in
            let tabs = await Self.fetchTabs(for: window)
            guard !Task.isCancelled, let self else { return }
            self.tabIndex[window.id] = tabs
            self.tabsLoading = false
            self.refreshLevelTabs(resetSelection: self.levelTabs.isEmpty)
        }
    }

    func scheduleTabIndex() {
        tabIndexTask?.cancel()
        guard visible, SwitchPreferences.shared.tabLevelEnabled, !filterText.isEmpty else { return }
        let batch = windows
            .filter { !$0.isWindowless && tabIndex[$0.id] == nil && AppTabs.supports(bundleID: $0.bundleID) }
            .prefix(10)
        guard !batch.isEmpty else { return }
        let windowsToIndex = Array(batch)
        tabIndexTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 120_000_000)
            await withTaskGroup(of: (CGWindowID, [AppTab]).self) { group in
                for window in windowsToIndex {
                    group.addTask { (window.id, await Self.fetchTabs(for: window)) }
                }
                for await (id, tabs) in group {
                    guard !Task.isCancelled else { return }
                    self?.tabIndex[id] = tabs
                    self?.refreshLevelTabs()
                    self?.refreshLauncherState()
                }
            }
        }
    }

    nonisolated static func fetchTabs(for window: WindowInfo) async -> [AppTab] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: AppTabs.tabs(
                    pid: window.pid,
                    bundleID: window.bundleID,
                    windowID: window.id,
                    windowTitle: window.title
                ))
            }
        }
    }
}
