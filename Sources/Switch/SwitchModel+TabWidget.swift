import AppKit

extension SwitchModel {
    static let tabWidgetConfiguredColumns = 3

    private static var learnedAt: [CGWindowID: Date] = [:]

    var tabWidgetColumns: Int {
        max(1, min(Self.tabWidgetConfiguredColumns, filteredTabCards.count))
    }

    var tabWidgetContentWidth: CGFloat {
        max(mainSize.width - PickerLayout.gridHorizontalPadding * 2, 1)
    }

    func resetTabWidget() {
        tabWidgetTask?.cancel()
        tabWidgetTask = nil
        tabWidgetActive = false
        tabWidgetPreselect = false
        tabWidgetFetching = false
        tabWidgetAwaitingBrowser = false
        tabWidgetLoading = false
        tabCardSelected = 0
        tabGridCache = [:]
        if !tabCards.isEmpty { tabCards = [] }
    }

    func isTabWidgetCandidate(_ window: WindowInfo) -> Bool {
        guard !window.isWindowless else { return false }
        if window.pid == armFrontmostPID { return true }
        if window.isHosted, window.bundleID == armFrontmostBundleID { return true }
        return BrowserTabs.handles(bundleID: armFrontmostBundleID) && BrowserTabs.handles(bundleID: window.bundleID)
    }

    func tabWidgetWindowsChanged() {
        guard tabWidgetActive else { return }
        rebuildTabCards()
        loadTabsForWidget()
    }

    func browserTabsDidChange() {
        if tabWidgetActive {
            tabWidgetAwaitingBrowser = false
            updateTabWidgetLoading()
            rebuildTabCards()
        }
        syncTabImages()
        pruneBrowserTabImages()
    }

    func rebuildTabCards() {
        guard tabWidgetActive else { return }
        let metadata = WindowEnumerator.spaceMetadata(cid: CGSMainConnectionID())
        let spaces = PickerGrouping.Spaces(currentIDs: metadata.currentSpaces, order: metadata.order, labels: metadata.labels)
        let built = TabCardBuilder.build(
            windows: windows,
            tabIndex: tabIndex,
            browserTabs: browserTabs,
            frontWindowID: armFrontWindowID,
            spaces: spaces,
            ordering: tabOrdering
        )
        guard built != tabCards else { return }
        let previous = filteredTabCards.indices.contains(tabCardSelected) ? filteredTabCards[tabCardSelected].id : nil
        tabCards = built
        if tabWidgetPreselect && filterText.isEmpty {
            tabCardSelected = TabCardBuilder.preselect(built)
        } else if let previous, let index = filteredTabCards.firstIndex(where: { $0.id == previous }) {
            tabCardSelected = index
        }
    }

    func refilterTabCards() {
        guard tabWidgetActive else {
            if !filteredTabCards.isEmpty { filteredTabCards = [] }
            if !tabCardSections.isEmpty { tabCardSections = [] }
            return
        }
        let query = Self.norm(filterText)
        if query.isEmpty {
            filteredTabCards = tabCards
            tabCardSections = PickerSections.runs(tabCards) { $0.section }
        } else {
            let scored: [(TabCard, Int)] = tabCards.compactMap { card in
                Self.fuzzyScore(pattern: query, target: Self.norm(card.searchText)).map { (card, $0) }
            }
            filteredTabCards = scored.sorted { $0.1 > $1.1 }.map(\.0)
            tabCardSections = []
        }
        tabGridCache = [:]
        tabCardSelected = min(tabCardSelected, max(filteredTabCards.count - 1, 0))
    }

    func tabGridLayout(contentWidth: CGFloat, columns: Int) -> PickerGridLayout {
        tabGridLayout(cards: filteredTabCards, sections: tabCardSections, contentWidth: contentWidth, columns: columns)
    }

    func unfilteredTabGridLayout(contentWidth: CGFloat, columns: Int) -> PickerGridLayout {
        tabGridLayout(cards: tabCards, sections: PickerSections.runs(tabCards) { $0.section }, contentWidth: contentWidth, columns: columns)
    }

    private func tabGridLayout(cards: [TabCard], sections: [PickerSection], contentWidth: CGFloat, columns: Int) -> PickerGridLayout {
        let baseHeight = CGFloat(max(SwitchPreferences.shared.thumbnailHeight, 150))
        var hasher = Hasher()
        hasher.combine(contentWidth)
        hasher.combine(columns)
        hasher.combine(baseHeight)
        for section in sections {
            hasher.combine(section.key.id)
            hasher.combine(section.range.lowerBound)
            hasher.combine(section.range.upperBound)
        }
        for card in cards {
            hasher.combine(card.id)
            hasher.combine(card.aspect.width)
            hasher.combine(card.aspect.height)
        }
        let key = hasher.finalize()
        if let cached = tabGridCache[key] { return cached }
        let config = BentoConfig(
            containerWidth: contentWidth,
            columns: columns,
            spacing: PickerLayout.gridSpacing,
            tilePadding: PickerLayout.tilePadding,
            baseThumbHeight: baseHeight,
            chromeHeight: PickerLayout.tileExtraHeight
        )
        let layout = PickerGridLayout.make(
            inputs: cards.map { BentoInput(windowSize: $0.aspect, weight: 1) },
            sections: sections,
            config: config,
            style: .bento
        )
        if tabGridCache.count > 6 { tabGridCache.removeAll() }
        tabGridCache[key] = layout
        return layout
    }

    func advanceTabCard(reverse: Bool, clamp: Bool) {
        let count = filteredTabCards.count
        guard count > 0 else { return }
        tabWidgetPreselect = false
        if clamp {
            tabCardSelected = reverse ? max(tabCardSelected - 1, 0) : min(tabCardSelected + 1, count - 1)
        } else {
            tabCardSelected = reverse ? (tabCardSelected - 1 + count) % count : (tabCardSelected + 1) % count
        }
    }

    func navigateTabCards(_ direction: HotkeyManager.Direction) {
        let count = filteredTabCards.count
        guard count > 0 else { return }
        tabWidgetPreselect = false
        let layout = tabGridLayout(contentWidth: tabWidgetContentWidth, columns: tabWidgetColumns)
        let target: BentoDirection
        switch direction {
        case .left: target = .left
        case .right: target = .right
        case .up: target = .up
        case .down: target = .down
        }
        if let next = layout.neighbor(of: tabCardSelected, target) {
            tabCardSelected = next
            return
        }
        switch direction {
        case .left: tabCardSelected = (tabCardSelected - 1 + count) % count
        case .right: tabCardSelected = (tabCardSelected + 1) % count
        case .up, .down: break
        }
    }

    func hoverTabCard(_ index: Int) {
        guard filteredTabCards.indices.contains(index), tabCardSelected != index else { return }
        tabWidgetPreselect = false
        tabCardSelected = index
    }

    func pickTabCard(_ index: Int) {
        guard filteredTabCards.indices.contains(index) else { return }
        tabWidgetPreselect = false
        tabCardSelected = index
        commitAndDismiss?()
    }

    func commitTabCard() {
        let cards = filteredTabCards
        guard cards.indices.contains(tabCardSelected) else {
            cancel()
            return
        }
        activateCard(cards[tabCardSelected])
        cancel()
    }

    func activateCard(_ card: TabCard) {
        switch card.source {
        case .tab(let tab): activate(tab)
        case .window(let window): _ = WindowFocuser.focus(window, bringHere: true)
        }
    }

    func updateTabWidgetLoading() {
        let loading = tabWidgetFetching || tabWidgetAwaitingBrowser
        if tabWidgetLoading != loading { tabWidgetLoading = loading }
    }

    private func loadTabsForWidget() {
        let gen = armGeneration
        let pending = windows.filter {
            !$0.isWindowless && tabIndex[$0.id] == nil
                && !BrowserTabs.handles(bundleID: $0.bundleID) && AppTabs.supports(bundleID: $0.bundleID)
        }
        guard !pending.isEmpty else {
            tabWidgetFetching = false
            updateTabWidgetLoading()
            return
        }
        tabWidgetTask?.cancel()
        tabWidgetFetching = true
        updateTabWidgetLoading()
        tabWidgetTask = Task { [weak self] in
            await withTaskGroup(of: (CGWindowID, [AppTab]).self) { group in
                for window in pending {
                    group.addTask { (window.id, await SwitchModel.fetchTabs(for: window)) }
                }
                for await (id, tabs) in group {
                    guard !Task.isCancelled, let self, self.armGeneration == gen, self.tabWidgetActive else { return }
                    self.tabIndex[id] = tabs
                    self.rebuildTabCards()
                    self.syncTabImages()
                }
            }
            guard !Task.isCancelled, let self, self.armGeneration == gen, self.tabWidgetActive else { return }
            self.pruneAppTabImages()
            self.tabWidgetFetching = false
            self.updateTabWidgetLoading()
        }
    }

    func learnFrontTabs() {
        let prefs = SwitchPreferences.shared
        guard prefs.capturesWindows, prefs.tabLevelEnabled || prefs.tabWidgetShortcut,
              let id = armFrontWindowID, let window = windows.first(where: { $0.id == id }),
              !window.isWindowless, !BrowserTabs.handles(bundleID: window.bundleID),
              AppTabs.supports(bundleID: window.bundleID), tabIndex[id] == nil else { return }
        if let last = Self.learnedAt[id], Date().timeIntervalSince(last) < 4 { return }
        Self.learnedAt[id] = Date()
        if Self.learnedAt.count > 64 { Self.learnedAt = Self.learnedAt.filter { Date().timeIntervalSince($0.value) < 4 } }
        let gen = armGeneration
        Task { [weak self] in
            let tabs = await SwitchModel.fetchTabs(for: window)
            guard let self, self.armGeneration == gen, self.visible, self.tabIndex[id] == nil else { return }
            self.tabIndex[id] = tabs
            self.syncTabImages()
        }
    }

    func syncTabImages() {
        guard !thumbnails.isEmpty else { return }
        let cache = TabImageCache.shared
        let browserWindows = windows.filter { BrowserTabs.handles(bundleID: $0.bundleID) }
        let activeBrowserTabs = browserTabs.isEmpty || browserWindows.isEmpty
            ? [:] : BrowserWindowMatcher.activeTabs(windows: browserWindows, tabs: browserTabs)
        for window in windows where !window.isWindowless {
            guard let image = thumbnails[window.id] else { continue }
            if let tab = activeBrowserTabs[window.id] {
                cache.store(image, for: TabImageCache.key(bundleID: tab.bundleID, pid: window.pid, tab: tab.stableKey))
            } else if let tabs = tabIndex[window.id], tabs.count >= 2, let selected = tabs.first(where: \.isSelected) {
                cache.store(image, for: TabImageCache.key(bundleID: window.bundleID, pid: window.pid, tab: selected.stableKey))
            }
        }
    }

    private func pruneAppTabImages() {
        let cache = TabImageCache.shared
        let apps = Dictionary(grouping: windows.filter { !$0.isWindowless && !BrowserTabs.handles(bundleID: $0.bundleID) }) {
            TabImageCache.owner(bundleID: $0.bundleID, pid: $0.pid)
        }
        for appWindows in apps.values {
            guard appWindows.allSatisfy({ tabIndex[$0.id] != nil }) else { continue }
            let keys = Set(appWindows.flatMap { (tabIndex[$0.id] ?? []).map(\.stableKey) })
            guard !keys.isEmpty else { continue }
            cache.prune(bundleID: appWindows[0].bundleID, pid: appWindows[0].pid, keeping: keys)
        }
    }

    private func pruneBrowserTabImages() {
        let cache = TabImageCache.shared
        for (bundleID, tabs) in Dictionary(grouping: browserTabs, by: \.bundleID) where !tabs.isEmpty {
            cache.prune(bundleID: bundleID, pid: 0, keeping: Set(tabs.map(\.stableKey)))
        }
    }
}
