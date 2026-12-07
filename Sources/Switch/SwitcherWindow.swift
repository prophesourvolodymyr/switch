import AppKit
import Combine
import SwiftUI

final class SwitcherWindow: NSPanel, NSWindowDelegate {
    private let model: SwitchModel
    private var resizeSink: AnyCancellable?
    private var focusSink: AnyCancellable?
    private var fadeGeneration = 0
    private var prewarmed = false
    private var applyingFrame = false
    private var pointerInside = false
    private var saveWork: DispatchWorkItem?
    private var shrinkWork: DispatchWorkItem?
    private var appliedTop: CGFloat = 0
    private var lastMainSize: NSSize?
    private var scrollMonitor: Any?

    static var widgetScreen: NSScreen?

    init(model: SwitchModel) {
        self.model = model
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 880, height: 560),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        delegate = self

        let host = NSHostingView(rootView: SwitchView().environmentObject(model))
        host.wantsLayer = true
        contentView = host
        host.addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))

        // The count changes under an open picker: the fresh sweep lands, ⌘W closes a row (#134).
        // The search bar comes and goes above the base, the tab strip below it. Settings can change under a sticky picker.
        let resizeTriggers: [AnyPublisher<Void, Never>] = [
            model.$windows.map { _ in }.eraseToAnyPublisher(),
            model.$filterText.map(\.isEmpty).removeDuplicates().map { _ in }.eraseToAnyPublisher(),
            model.$searchBarReserved.removeDuplicates().map { _ in }.eraseToAnyPublisher(),
            model.$zone.removeDuplicates().map { _ in }.eraseToAnyPublisher(),
            model.$levelTabs.map(\.isEmpty).removeDuplicates().map { _ in }.eraseToAnyPublisher(),
            model.$browserTabs.map(\.isEmpty).removeDuplicates().map { _ in }.eraseToAnyPublisher(),
            model.$tabWidgetActive.removeDuplicates().map { _ in }.eraseToAnyPublisher(),
            model.$tabCards.map(\.count).removeDuplicates().map { _ in }.eraseToAnyPublisher(),
            SwitchPreferences.shared.objectWillChange.map { _ in }.eraseToAnyPublisher(),
        ]
        resizeSink = Publishers.MergeMany(resizeTriggers)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                guard let self, self.isVisible else { return }
                self.layout(on: self.screen)
            }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            MainActor.assumeIsolated { self?.boostScroll(event) }
            return event
        }
        focusSink = model.$visible
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateWidgetAlpha() }
    }

    override var canBecomeKey: Bool { !widgetOn }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .otherMouseUp, event.buttonNumber == 2, model.visible,
           model.mode != .spaces,
           !UserDefaults.standard.bool(forKey: SwitchPreferences.disableMouseKey),
           let wid = model.pointerWindowID {
            model.closeWindow(withWindowID: wid)
            return
        }
        super.sendEvent(event)
    }

    override func mouseEntered(with event: NSEvent) {
        pointerInside = true
        updateWidgetAlpha()
    }

    override func mouseExited(with event: NSEvent) {
        pointerInside = false
        updateWidgetAlpha()
    }

    private var widgetOn: Bool { SwitchPreferences.shared.widgetMode }

    private var reducesMotion: Bool {
        SwitchPreferences.shared.effectiveDisableAnimations || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private var launcherReserve: CGFloat {
        model.showsLauncher ? PickerLayout.launcherGap + PickerLayout.launcherHeight : 0
    }

    private var topReserve: CGFloat {
        guard !widgetOn, model.searchBarReserved else { return 0 }
        return PickerLayout.launcherGap + PickerLayout.searchBarHeight
    }

    private var accessoriesReserve: CGFloat {
        guard !widgetOn else { return launcherReserve }
        var total = launcherReserve + topReserve
        if model.showsTabStrip { total += PickerLayout.launcherGap + PickerLayout.tabStripHeight }
        return total
    }

    private var previewBaseOrigin: NSPoint?
    private var previewAspect: CGFloat = 1.6

    private func panelSizes(on screen: NSScreen?) -> (main: NSSize, total: NSSize, top: CGFloat) {
        let accessories = accessoriesReserve
        let model = model
        let main: NSSize
        if model.tabWidgetActive {
            main = SwitcherPanelSize.tabWidget(cardCount: model.tabCards.count, screen: screen, reserve: accessories) { width, columns, limit in
                model.unfilteredTabGridLayout(contentWidth: width, columns: columns).fittedHeight(limit: limit)
            }
        } else {
            let sections = model.unfilteredSections
            main = SwitcherPanelSize.current(
                mode: model.mode,
                itemCount: model.windows.count,
                showHeader: model.showsHeader,
                screen: screen,
                reserve: accessories,
                sections: sections,
                uniform: !model.usesBento
            ) { width, columns, limit in
                model.gridLayout(for: model.windows, contentWidth: width, columns: columns, sections: sections).fittedHeight(limit: limit)
            }
        }
        let stripWidth = model.showsLauncher ? LauncherStrip.contentWidth(count: model.launcherApps.count) : 0
        return (main, NSSize(width: max(main.width, stripWidth), height: main.height + accessories), topReserve)
    }

    /// Sized to the unfiltered count, so typing doesn't resize the panel on every key.
    func layout(on screen: NSScreen?) {
        if widgetOn {
            layoutWidget(on: screen)
            return
        }
        let sizes = panelSizes(on: screen)
        model.mainSize = sizes.main
        model.panelSize = sizes.total
        shrinkWork?.cancel()
        shrinkWork = nil
        if model.previewing, let host = screen ?? self.screen {
            setContentSize(sizes.total)
            let split = previewSplit(on: host)
            previewBaseOrigin = split.baseFrame.origin
            LivePreviewController.shared.update(region: split.previewRegion)
        }
        if let origin = previewBaseOrigin {
            setContentSize(sizes.total)
            setFrameOrigin(origin)
            appliedTop = sizes.top
            lastMainSize = sizes.main
            return
        }
        guard let screen else {
            setContentSize(sizes.total)
            return
        }
        let visible = screen.visibleFrame
        let previousMain = lastMainSize
        lastMainSize = sizes.main
        guard isVisible else {
            setContentSize(sizes.total)
            setFrameOrigin(NSPoint(x: visible.midX - frame.width / 2, y: visible.midY - frame.height / 2))
            appliedTop = sizes.top
            return
        }
        let mainChanged = previousMain.map { abs($0.width - sizes.main.width) > 0.5 || abs($0.height - sizes.main.height) > 0.5 } ?? true
        if mainChanged {
            recenter(to: sizes.total, top: sizes.top, within: visible)
        } else {
            resizeKeepingBase(to: sizes.total, top: sizes.top, within: visible)
        }
    }

    private func recenter(to size: NSSize, top: CGFloat, within visible: NSRect) {
        setFrame(NSRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2, width: size.width, height: size.height), display: true)
        appliedTop = top
        invalidateShadow()
    }

    private func resizeKeepingBase(to size: NSSize, top: CGFloat, within visible: NSRect) {
        let current = frame
        let baseTop = current.maxY - appliedTop
        let maxY = min(baseTop + top, visible.maxY)
        let belowNow = current.height - appliedTop
        let belowNew = size.height - top
        let growing = belowNew >= belowNow - 0.5
        let height = top + (growing ? belowNew : belowNow)
        var origin = NSPoint(x: current.midX - size.width / 2, y: maxY - height)
        origin.y = max(origin.y, visible.minY + 8)
        appliedTop = top
        setFrame(NSRect(origin: origin, size: NSSize(width: size.width, height: height)), display: true)
        invalidateShadow()
        guard !growing else { return }
        let settle = { [weak self] in
            guard let self, self.isVisible, !self.widgetOn else { return }
            let topEdge = self.frame.maxY
            self.setFrame(NSRect(x: self.frame.midX - size.width / 2, y: topEdge - size.height, width: size.width, height: size.height), display: true)
            self.invalidateShadow()
        }
        guard !reducesMotion else { return settle() }
        let work = DispatchWorkItem(block: settle)
        shrinkWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.34, execute: work)
    }

    private func boostScroll(_ event: NSEvent) {
        guard event.window === self, model.visible, let content = contentView else { return }
        let factor = CGFloat(SwitchPreferences.shared.scrollSpeed)
        guard factor > 1.01 else { return }
        let point = content.convert(event.locationInWindow, from: nil)
        guard let scroll = ScrollBoost.verticalScrollView(in: content, at: point) else { return }
        let before = scroll.contentView.bounds.origin.y
        RunLoop.main.perform(inModes: [.common]) {
            MainActor.assumeIsolated { ScrollBoost.amplify(scroll, from: before, factor: factor) }
        }
    }

    func prewarm() {
        guard !prewarmed, !widgetOn, let screen = Self.pickerScreen() else { return }
        prewarmed = true
        let placeholders = Self.warmupWindows()
        let seeded = model.windows.isEmpty && !model.visible
        if seeded {
            model.thumbnails = Self.warmupThumbnails(for: placeholders)
            model.windows = placeholders
        }
        layout(on: screen)
        alphaValue = 0.01
        ignoresMouseEvents = true
        orderFrontRegardless()
        contentView?.layoutSubtreeIfNeeded()
        displayIfNeeded()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self else { return }
            if seeded, !self.model.visible, self.model.windows.first?.id == placeholders.first?.id {
                self.model.windows = []
                self.model.thumbnails = [:]
            }
            guard !self.model.visible, !self.widgetOn else { return }
            self.orderOut(nil)
            self.alphaValue = 1
            self.ignoresMouseEvents = false
        }
    }

    private static func warmupWindows() -> [WindowInfo] {
        (0..<8).map { index in
            let wide = index.isMultiple(of: 2)
            return WindowInfo(
                id: CGWindowID(UInt32.max - UInt32(index)),
                pid: 0,
                appName: "Warm up",
                bounds: CGRect(x: 0, y: 0, width: wide ? 1440 : 800, height: wide ? 900 : 520),
                title: "Warm up",
                bundleID: index.isMultiple(of: 3) ? "com.apple.Safari" : "com.apple.finder"
            )
        }
    }

    private static func warmupThumbnails(for windows: [WindowInfo]) -> [CGWindowID: NSImage] {
        var thumbnails: [CGWindowID: NSImage] = [:]
        for window in windows {
            thumbnails[window.id] = NSImage(size: NSSize(width: 32, height: 20), flipped: false) { rect in
                NSColor(white: 0.3, alpha: 1).setFill()
                rect.fill()
                return true
            }
        }
        return thumbnails
    }

    func prepare() {
        guard !widgetOn else { return }
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        if !model.previewing { previewBaseOrigin = nil }
        fadeGeneration &+= 1
        layout(on: Self.pickerScreen())
        guard !isVisible else { return }
        alphaValue = 0.01
        ignoresMouseEvents = true
        orderFrontRegardless()
    }

    func present() {
        // Re-asserted every present so the panel migrates across Spaces.
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        if !model.previewing { previewBaseOrigin = nil }
        fadeGeneration &+= 1
        ignoresMouseEvents = false
        if widgetOn {
            layout(on: widgetHostScreen)
            orderFrontRegardless()
            updateWidgetAlpha()
            return
        }
        layout(on: Self.pickerScreen())
        if !isVisible { alphaValue = reducesMotion ? 1 : 0.01 }
        orderFrontRegardless()
        makeKey()
        guard !reducesMotion else { alphaValue = 1; return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.06
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            animator().alphaValue = 1
        }
    }

    func dismiss(immediately: Bool = false) {
        if widgetOn {
            updateWidgetAlpha()
            return
        }
        fadeOutAndHide(immediately: immediately)
    }

    private func fadeOutAndHide(immediately: Bool = false) {
        fadeGeneration &+= 1
        let generation = fadeGeneration
        guard isVisible, !reducesMotion, !immediately else {
            orderOut(nil)
            alphaValue = 1
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.07
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, self.fadeGeneration == generation else { return }
            self.orderOut(nil)
            self.alphaValue = 1
        })
    }

    static func pickerScreen() -> NSScreen? {
        if SwitchPreferences.shared.widgetMode, let screen = widgetScreen { return screen }
        switch SwitchPreferences.shared.pickerDisplay {
        case .mouse:
            let cursor = NSEvent.mouseLocation
            return NSScreen.screens.first(where: { NSMouseInRect(cursor, $0.frame, false) })
                ?? NSScreen.main
        case .active:
            // NSScreen.main is the screen holding the key window, not the primary display.
            return NSScreen.main
        case .primary:
            return NSScreen.screens.first
        }
    }
}

extension SwitcherWindow {
    var widgetHostScreen: NSScreen? {
        if let saved = savedWidgetFrame, let screen = NSScreen.screens.first(where: { $0.visibleFrame.intersects(saved) }) {
            return screen
        }
        return Self.pickerScreen() ?? NSScreen.main
    }

    func enterWidget(animated: Bool) {
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        styleMask.insert(.resizable)
        isMovable = true
        isMovableByWindowBackground = true
        minSize = NSSize(width: 240, height: 150)
        ignoresMouseEvents = false
        fadeGeneration &+= 1
        let screen = widgetHostScreen
        Self.widgetScreen = screen
        let wasVisible = isVisible
        let target = widgetFrame(on: screen)
        publish(frame: target)
        if wasVisible {
            apply(frame: target, animated: animated)
        } else {
            apply(frame: target, animated: false)
            alphaValue = 0
            orderFrontRegardless()
        }
        updateWidgetAlpha()
    }

    func exitWidget(animated: Bool) {
        styleMask.remove(.resizable)
        isMovable = false
        isMovableByWindowBackground = false
        Self.widgetScreen = nil
        if model.visible {
            let screen = Self.pickerScreen()
            layoutCentered(on: screen, animated: animated)
            alphaValue = 1
        } else {
            fadeOutAndHide()
        }
    }

    func resetWidgetFrame() {
        SwitchPreferences.shared.widgetFrameString = ""
        guard widgetOn else { return }
        let target = widgetFrame(on: widgetHostScreen)
        publish(frame: target)
        apply(frame: target, animated: true)
    }

    func windowDidMove(_ notification: Notification) {
        persistFrameIfUserDriven()
    }

    func windowDidResize(_ notification: Notification) {
        guard widgetOn, !applyingFrame else { return }
        publish(frame: frame)
        persistFrameIfUserDriven()
    }

    private func layoutCentered(on screen: NSScreen?, animated: Bool) {
        let sizes = panelSizes(on: screen)
        model.mainSize = sizes.main
        model.panelSize = sizes.total
        appliedTop = sizes.top
        lastMainSize = sizes.main
        let visible = (screen ?? NSScreen.main)?.visibleFrame ?? frame
        let target = NSRect(
            x: visible.midX - sizes.total.width / 2,
            y: visible.midY - sizes.total.height / 2,
            width: sizes.total.width,
            height: sizes.total.height
        )
        apply(frame: target, animated: animated)
    }

    fileprivate func layoutWidget(on screen: NSScreen?) {
        lastMainSize = nil
        appliedTop = 0
        let target = widgetFrame(on: screen ?? widgetHostScreen)
        publish(frame: target)
        apply(frame: target, animated: false)
    }

    fileprivate func updateWidgetAlpha() {
        guard widgetOn, isVisible, !applyingFrame else { return }
        let focused = model.visible || pointerInside
        let target = focused ? 1 : CGFloat(min(max(SwitchPreferences.shared.widgetIdleOpacity, 0.2), 1))
        guard !reducesMotion else {
            alphaValue = target
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            animator().alphaValue = target
        }
    }

    private var savedWidgetFrame: NSRect? {
        let stored = SwitchPreferences.shared.widgetFrameString
        guard !stored.isEmpty else { return nil }
        let rect = NSRectFromString(stored)
        guard rect.width >= 200, rect.height >= 120 else { return nil }
        return rect
    }

    private func widgetFrame(on screen: NSScreen?) -> NSRect {
        let reserve = launcherReserve
        if let saved = savedWidgetFrame, NSScreen.screens.contains(where: { $0.visibleFrame.intersects(saved) }) {
            return saved
        }
        let visible = (screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let main = SwitcherPanelSize.widgetSize(count: model.windows.count, screen: screen, reserve: reserve)
        let stripWidth = model.showsLauncher ? LauncherStrip.contentWidth(count: model.launcherApps.count) : 0
        let size = NSSize(width: max(main.width, stripWidth), height: main.height + reserve)
        let margin: CGFloat = 20
        let corner = SwitchPreferences.shared.widgetCorner
        let x = corner.isLeft ? visible.minX + margin : visible.maxX - size.width - margin
        let y = corner.isTop ? visible.maxY - size.height - margin : visible.minY + margin
        return NSRect(x: x, y: y, width: size.width, height: size.height)
    }

    private func publish(frame target: NSRect) {
        let reserve = launcherReserve
        model.panelSize = target.size
        model.mainSize = CGSize(width: target.width, height: max(target.height - reserve, 100))
    }

    private func apply(frame target: NSRect, animated: Bool) {
        applyingFrame = true
        guard animated, !reducesMotion, isVisible else {
            setFrame(target, display: true)
            applyingFrame = false
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.30
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
            animator().setFrame(target, display: true)
        }, completionHandler: { [weak self] in
            self?.applyingFrame = false
            self?.updateWidgetAlpha()
        })
    }

    private func persistFrameIfUserDriven() {
        guard widgetOn, !applyingFrame else { return }
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            SwitchPreferences.shared.widgetFrameString = NSStringFromRect(self.frame)
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }
}

@MainActor
private enum SwitcherPanelSize {
    private static let maxScreenFraction: CGFloat = 0.92
    private static var prefs: SwitchPreferences { .shared }

    static func current(
        mode: HotkeyManager.Mode,
        itemCount: Int,
        showHeader: Bool,
        screen: NSScreen?,
        reserve: CGFloat,
        sections: [PickerSection],
        uniform: Bool,
        gridHeight: (CGFloat, Int, CGFloat) -> CGFloat
    ) -> NSSize {
        let widthScale = CGFloat(SwitchPreferences.clampedPanelWidthScale(prefs.panelWidthScale))
        let count = max(itemCount, 1)
        // Every mode sizes to the window count; a fixed panel leaves rows of empty backdrop (#134).
        let header = showHeader ? PickerLayout.headerHeight : 0
        if prefs.pickerStyle == .headless {
            return fit(NSSize(width: PickerLayout.headlessWidth, height: PickerLayout.headlessHeight + header), on: screen, reserve: reserve)
        }
        let size = (mode == .spaces || prefs.listLayout)
            ? listSize(count: count, sections: sections, header: header, showHeader: showHeader, widthScale: widthScale, screen: screen, reserve: reserve)
            : gridSize(
                count: count,
                header: header,
                widthScale: widthScale,
                screen: screen,
                reserve: reserve,
                configuredColumns: max(prefs.gridColumns, 1),
                baseThumb: CGFloat(prefs.capturesWindows ? prefs.thumbnailHeight : SwitchPreferences.compactThumbnailHeight),
                uniform: uniform,
                gridHeight: gridHeight
            )
        return fit(size, on: screen, reserve: reserve)
    }

    static func tabWidget(cardCount: Int, screen: NSScreen?, reserve: CGFloat, gridHeight: (CGFloat, Int, CGFloat) -> CGFloat) -> NSSize {
        let widthScale = CGFloat(SwitchPreferences.clampedPanelWidthScale(prefs.panelWidthScale))
        let size = gridSize(
            count: max(cardCount, 1),
            header: 0,
            widthScale: widthScale,
            screen: screen,
            reserve: reserve,
            configuredColumns: SwitchModel.tabWidgetConfiguredColumns,
            baseThumb: CGFloat(max(prefs.thumbnailHeight, 150)),
            uniform: false,
            gridHeight: gridHeight
        )
        return fit(size, on: screen, reserve: reserve)
    }

    static func widgetSize(count: Int, screen: NSScreen?, reserve: CGFloat) -> NSSize {
        let rows = max(1, min(max(count, 1), 8))
        let rowHeight = PickerLayout.listRowHeight(preview: prefs.capturesWindows && prefs.verticalShowPreview, icon: prefs.appIconSize)
        let chrome = PickerLayout.widgetGrabberHeight + PickerLayout.listTopPadding(showHeader: false) + PickerLayout.listBottomPadding
        let height = chrome + CGFloat(rows) * rowHeight + CGFloat(rows - 1) * PickerLayout.listRowSpacing
        let ceiling = (screen?.visibleFrame.height ?? 900) * 0.7 - reserve
        return NSSize(width: PickerLayout.widgetWidth, height: max(160, min(height, ceiling)))
    }

    // Whole rows only: a screen-capped height leaves a clipped row at the bottom (#132).
    // Padding to the minimum only happens when every row is visible; padding a capped panel shows part of the next row.
    private static func listSize(count: Int, sections: [PickerSection], header: CGFloat, showHeader: Bool, widthScale: CGFloat, screen: NSScreen?, reserve: CGFloat) -> NSSize {
        let rowHeight = PickerLayout.listRowHeight(preview: prefs.capturesWindows && prefs.verticalShowPreview, icon: prefs.appIconSize)
        let chrome = header + PickerLayout.listTopPadding(showHeader: showHeader) + PickerLayout.listBottomPadding
        let limit = screen.map { $0.visibleFrame.height * maxScreenFraction - reserve - chrome } ?? .greatestFiniteMagnitude
        let content = PickerListMetrics.fittedHeight(
            rowCount: count, sections: sections, rowHeight: rowHeight,
            rowGap: PickerLayout.listRowSpacing, maxRows: prefs.maxListRows, limit: limit
        )
        let full = PickerListMetrics.fittedHeight(
            rowCount: count, sections: sections, rowHeight: rowHeight,
            rowGap: PickerLayout.listRowSpacing, maxRows: count, limit: .greatestFiniteMagnitude
        )
        let height = chrome + content
        // Floor: narrow rows keep room for text.
        return NSSize(
            width: max(SwitchPreferences.minListPanelWidth, SwitchPreferences.defaultListPanelWidth * widthScale),
            height: content >= full - 0.5 ? max(260, height) : height
        )
    }

    private static func gridSize(
        count: Int,
        header: CGFloat,
        widthScale: CGFloat,
        screen: NSScreen?,
        reserve: CGFloat,
        configuredColumns: Int,
        baseThumb: CGFloat,
        uniform: Bool,
        gridHeight: (CGFloat, Int, CGFloat) -> CGFloat
    ) -> NSSize {
        let columns = PickerLayout.gridColumns(configured: configuredColumns, count: count)
        let baseWidth: CGFloat = CGFloat(SwitchPreferences.defaultGridPanelWidth) * widthScale
        let horizontalPadding = PickerLayout.gridHorizontalPadding * 2
        let usable = baseWidth - horizontalPadding - CGFloat(configuredColumns - 1) * PickerLayout.gridSpacing
        let scale = PickerLayout.tileScale(configured: configuredColumns, count: count)
        let columnWidth = usable / CGFloat(configuredColumns) * scale
        let width = max(560, horizontalPadding + CGFloat(columns) * columnWidth + CGFloat(columns - 1) * PickerLayout.gridSpacing)

        let chrome = header + PickerLayout.gridTopPadding + PickerLayout.gridBottomPadding
        let screenCeiling = screen.map { $0.visibleFrame.height * maxScreenFraction - reserve } ?? .greatestFiniteMagnitude
        let rows = CGFloat(max(prefs.maxGridRows, 1))
        let rowsHeight = rows * (baseThumb * scale + PickerLayout.tileExtraHeight) + (rows - 1) * PickerLayout.gridSpacing
        let limit = uniform
            ? min(screenCeiling - chrome, rowsHeight)
            : min(screenCeiling, max((chrome + rowsHeight) * 1.25, 480)) - chrome
        let content = gridHeight(width - horizontalPadding, columns, max(limit, 1))
        return NSSize(width: width, height: max(320, chrome + content))
    }

    private static func fit(_ size: NSSize, on screen: NSScreen?, reserve: CGFloat) -> NSSize {
        guard let screen else { return size }
        let visible = screen.visibleFrame
        return NSSize(
            width: min(size.width, visible.width * maxScreenFraction),
            height: min(size.height, visible.height * maxScreenFraction - reserve)
        )
    }
}

extension SwitcherWindow {
    fileprivate func previewSplit(on screen: NSScreen) -> PreviewSplit {
        PreviewSplit.make(
            visibleFrame: screen.visibleFrame,
            baseSize: model.panelSize,
            windowAspect: previewAspect,
            margin: 24,
            gap: 18
        )
    }

    func showPreview(for target: WindowInfo) -> Bool {
        guard !widgetOn, isVisible, let host = screen ?? Self.pickerScreen() else { return false }
        previewAspect = max(target.bounds.width, 1) / max(target.bounds.height, 1)
        let split = previewSplit(on: host)
        guard split.previewRegion.width >= LivePreviewLayout.minimumRegionSide,
              split.previewRegion.height >= LivePreviewLayout.minimumRegionSide else { return false }
        previewBaseOrigin = split.baseFrame.origin
        apply(frame: NSRect(origin: split.baseFrame.origin, size: frame.size), animated: true)
        let controller = LivePreviewController.shared
        controller.reducesMotion = reducesMotion
        controller.show(windowID: target.id, title: target.title, appName: target.appName, region: split.previewRegion, on: host)
        return true
    }

    func hidePreview() {
        let stillShowing = model.visible && isVisible && !widgetOn
        LivePreviewController.shared.hide(animated: stillShowing)
        previewBaseOrigin = nil
        guard stillShowing, let host = screen ?? Self.pickerScreen() else { return }
        let visible = host.visibleFrame
        apply(
            frame: NSRect(
                x: visible.midX - frame.width / 2,
                y: visible.midY - frame.height / 2,
                width: frame.width,
                height: frame.height
            ),
            animated: true
        )
    }
}
