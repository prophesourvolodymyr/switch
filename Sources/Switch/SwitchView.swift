import SwiftUI

/// Numbers the panel sizer shares with the view, or whole-row sizing clips.
enum PickerLayout {
    static let headerHeight: CGFloat = 26
    static let listRowSpacing: CGFloat = 4
    static let listBottomPadding: CGFloat = 10
    /// Without a header the list keeps a little more air at the top.
    static func listTopPadding(showHeader: Bool) -> CGFloat { showHeader ? 10 : 14 }
    /// Pinned on the row: two text lines need 32pt, a preview 50pt, plus 6pt above and below.
    static func listRowHeight(preview: Bool, icon: CGFloat) -> CGFloat { max(preview ? 50 : 32, icon) + 12 }
    static let gridSpacing: CGFloat = 14
    static let gridHorizontalPadding: CGFloat = 22
    static let gridTopPadding: CGFloat = 4
    static let gridBottomPadding: CGFloat = 12
    /// Never more columns than windows, so a short list leaves no empty slots.
    static func gridColumns(configured: Int, count: Int) -> Int { max(1, min(configured, count)) }
    /// Fewer columns than configured get bigger tiles, capped at 1.5x.
    static func tileScale(configured: Int, count: Int) -> CGFloat {
        min(1.5, (CGFloat(max(configured, 1)) / CGFloat(gridColumns(configured: configured, count: count))).squareRoot())
    }
    static let tilePadding: CGFloat = 9
    static let tileTitleSpacing: CGFloat = 7
    static let tileTitleHeight: CGFloat = 16
    /// A tile's height beyond its thumbnail.
    static let tileExtraHeight = tilePadding * 2 + tileTitleSpacing + tileTitleHeight
    static let launcherHeight: CGFloat = 64
    static let launcherGap: CGFloat = 10
    static let headlessWidth: CGFloat = 300
    static let headlessHeight: CGFloat = 276
    static let headlessIcon: CGFloat = 132
    static let widgetGrabberHeight: CGFloat = 22
    static let widgetWidth: CGFloat = 320
    static let tabStripHeight: CGFloat = 58
}

struct SwitchView: View {
    @EnvironmentObject var model: SwitchModel
    @ObservedObject private var prefs = SwitchPreferences.shared
    @Namespace private var selectionNS
    @State private var hoveredID: CGWindowID?
    @State private var openMouseLocation: CGPoint = .zero
    @State private var hasMouseMovedSinceOpen = false
    @State private var lastSelectionFromMouse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func handleHover(_ isHovering: Bool, windowID: CGWindowID, index: Int) {
        guard !prefs.disableMouse else { return }
        guard isHovering else {
            if model.pointerWindowID == windowID { model.pointerWindowID = nil }
            if hoveredID == windowID { hoveredID = nil }
            return
        }
        model.pointerWindowID = windowID
        // Ignore hover until cursor has actually moved 10pt+ since panel opened.
        // Otherwise a static cursor parked over a tile hijacks the default selection.
        if !hasMouseMovedSinceOpen {
            let loc = NSEvent.mouseLocation
            if hypot(loc.x - openMouseLocation.x, loc.y - openMouseLocation.y) < 10 { return }
            hasMouseMovedSinceOpen = true
        }
        hoveredID = windowID
        if !prefs.clickOnly && model.selected != index {
            lastSelectionFromMouse = true
            model.selected = index
        }
        model.schedulePreviewHover(windowID: windowID)
    }

    private func handleTap(index: Int) {
        guard !prefs.disableMouse else { return }
        lastSelectionFromMouse = true
        model.selected = index
        model.commitAndDismiss?()
    }

    @ViewBuilder
    private func windowBadge(for window: WindowInfo) -> some View {
        if let text = window.badgeText {
            capsuleBadge(text)
        }
    }

    private func capsuleBadge(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold))
            .tracking(0.5)
            .foregroundStyle(.white.opacity(0.9))
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Color.black.opacity(0.55))
            .clipShape(Capsule())
    }

    private var showHeader: Bool { model.showsHeader }

    private var isSpaceMode: Bool { model.mode == .spaces }
    private var animationsEnabled: Bool { !prefs.disableAnimations && !reduceMotion }

    private func switcherAnimation(_ animation: Animation) -> Animation? {
        animationsEnabled ? animation : nil
    }

    private var baseShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: prefs.baseCornerRadius, style: .continuous)
    }

    private var cardRadius: CGFloat {
        CGFloat(prefs.cardCornerRadius)
    }

    private var rowRadius: CGFloat {
        min(cardRadius, 20)
    }

    private var widgetGrabber: some View {
        ZStack {
            Capsule()
                .fill(Color.white.opacity(0.32))
                .frame(width: 40, height: 4)
            HStack {
                Spacer()
                Button {
                    prefs.widgetMode = false
                } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(Color.white.opacity(0.6))
                        .frame(width: 22, height: PickerLayout.widgetGrabberHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, 12)
                .accessibilityLabel("Return the picker to the center")
            }
        }
        .frame(height: PickerLayout.widgetGrabberHeight)
    }

    private var mainBase: some View {
        VStack(spacing: 0) {
            if prefs.widgetMode { widgetGrabber }
            if showHeader { header }
            if prefs.pickerStyle == .headless && !prefs.widgetMode { headlessCard } else { grid }
            if model.showsTabStrip && !prefs.widgetMode { tabStrip }
        }
        .frame(width: model.mainSize.width, height: model.mainSize.height)
        .clipShape(baseShape)
        .background {
            BlackGlassSurface(
                shape: baseShape,
                look: prefs.backgroundBlur.look,
                forceOpaque: prefs.glassBase == .solid,
                frosted: prefs.glassBase == .frosted
            )
        }
    }

    var body: some View {
        VStack(spacing: PickerLayout.launcherGap) {
            mainBase
            if model.showsLauncher { LauncherStrip() }
        }
        .frame(width: model.panelSize.width, height: model.panelSize.height, alignment: .top)
        .environment(\.colorScheme, .dark)
        .onChange(of: model.visible) { _, isVisible in
            if isVisible {
                openMouseLocation = NSEvent.mouseLocation
                hasMouseMovedSinceOpen = false
                lastSelectionFromMouse = false
                hoveredID = nil
            }
        }
        // A resize slides rows under a parked pointer; hover waits for real movement again.
        .onChange(of: model.panelSize) {
            openMouseLocation = NSEvent.mouseLocation
            hasMouseMovedSinceOpen = false
        }
        .onChange(of: model.previewing) {
            openMouseLocation = NSEvent.mouseLocation
            hasMouseMovedSinceOpen = false
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            if !model.filterText.isEmpty {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(model.filterText)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22)
        .frame(height: PickerLayout.headerHeight)
    }

    private var grid: some View {
        ZStack {
            let list = model.filteredWindows
            let isList = isSpaceMode || prefs.listLayout
            if list.isEmpty {
                emptyState
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        if isList {
                            LazyVStack(spacing: PickerLayout.listRowSpacing) {
                                ForEach(Array(list.enumerated()), id: \.element.id) { idx, w in
                                    listRow(window: w, index: idx)
                                        .id(w.id)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 1) // room for the selection ring's stroke
                        } else if model.usesBento {
                            let layout = model.bentoLayout(for: list, contentWidth: model.bentoContentWidth, columns: model.bentoColumns)
                            BentoFlow(frames: layout.frames, size: layout.contentSize) {
                                ForEach(Array(list.enumerated()), id: \.element.id) { idx, w in
                                    tile(window: w, index: idx, thumbHeight: layout.thumbHeights[idx])
                                        .id(w.id)
                                }
                            }
                            .frame(width: layout.contentSize.width, height: layout.contentSize.height)
                            .padding(.horizontal, PickerLayout.gridHorizontalPadding)
                            .padding(.top, PickerLayout.gridTopPadding)
                            .padding(.bottom, PickerLayout.gridBottomPadding)
                        } else {
                            LazyVGrid(columns: gridColumns, spacing: PickerLayout.gridSpacing) {
                                ForEach(Array(list.enumerated()), id: \.element.id) { idx, w in
                                    tile(window: w, index: idx)
                                        .id(w.id)
                                }
                            }
                            .padding(.horizontal, PickerLayout.gridHorizontalPadding)
                            .padding(.top, PickerLayout.gridTopPadding)
                            .padding(.bottom, PickerLayout.gridBottomPadding)
                        }
                    }
                    // Initial too: the ScrollView is rebuilt each arm in the same update that sets the selection.
                    .onChange(of: model.selected, initial: true) { _, new in
                        // Skip auto-scroll when selection came from mouse hover;
                        // user is already looking at where they're pointing.
                        if lastSelectionFromMouse {
                            lastSelectionFromMouse = false
                            return
                        }
                        let cur = model.filteredWindows
                        guard cur.indices.contains(new) else { return }
                        withAnimation(switcherAnimation(.easeInOut(duration: 0.22))) {
                            // nil anchor: the least scroll that shows the whole row.
                            proxy.scrollTo(cur[new].id, anchor: nil)
                        }
                    }
                    // The list's padding sits outside the viewport so a scroll always ends on whole rows (#132).
                    .padding(.top, isList ? PickerLayout.listTopPadding(showHeader: showHeader) - 1 : 0)
                    .padding(.bottom, isList ? PickerLayout.listBottomPadding - 1 : 0)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: model.filterText.isEmpty ? "rectangle.stack" : "magnifyingglass")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.tertiary)
            Text(model.filterText.isEmpty ? "No windows" : "No matches")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .transition(.scale(scale: 0.98).combined(with: .opacity))
    }

    private var tabStrip: some View {
        let tabs = model.stripTabs
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(model.tabStripTitle)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if model.tabsLoading {
                    ProgressView().controlSize(.mini)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 22)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if tabs.isEmpty {
                            Text(model.tabsLoading ? "Looking for tabs…" : "No tabs here")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.tertiary)
                                .padding(.vertical, 6)
                        }
                        ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                            tabChip(tab, focused: model.zone == .tabs && model.tabSelected == index)
                                .id(tab.id)
                        }
                    }
                    .padding(.horizontal, 22)
                }
                .onChange(of: model.tabSelected) { _, new in
                    guard model.zone == .tabs, tabs.indices.contains(new) else { return }
                    withAnimation(switcherAnimation(.easeInOut(duration: 0.18))) {
                        proxy.scrollTo(tabs[new].id, anchor: .center)
                    }
                }
            }
        }
        .frame(height: PickerLayout.tabStripHeight - 8, alignment: .top)
        .padding(.bottom, 8)
    }

    private func tabChip(_ tab: PickerTab, focused: Bool) -> some View {
        Button {
            model.activateTab(tab)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: tab.symbol)
                Text(tab.title.isEmpty ? tab.appName : tab.title).lineLimit(1)
                if tab.isCurrent {
                    Circle().fill(prefs.accent.color).frame(width: 5, height: 5)
                }
            }
            .font(.system(size: 11, weight: focused ? .bold : .medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background {
                ZStack {
                    ToshCardGlass(shape: Capsule(), interactive: true, flat: Color.white.opacity(0.08))
                    if focused { Capsule().fill(prefs.accent.color.opacity(0.30)) }
                }
            }
            .overlay(Capsule().strokeBorder(focused ? prefs.accent.color : Color.clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .help([tab.appName, tab.detail].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
        .accessibilityLabel(tab.title.isEmpty ? tab.appName : tab.title)
    }

    private func stoplights(for window: WindowInfo) -> some View {
        ToshTrafficLightGroup(spacing: 5) { hovering in
            ToshTrafficLightButton(kind: .close, diameter: 13, showsGlyph: hovering, label: "Close window") {
                model.close(window)
            }
            ToshTrafficLightButton(kind: .minimize, diameter: 13, showsGlyph: hovering, label: "Minimize") {
                AXHelpers.press(kAXMinimizeButtonAttribute, of: window)
            }
            ToshTrafficLightButton(kind: .zoom, diameter: 13, showsGlyph: hovering, label: "Zoom") {
                AXHelpers.press(kAXZoomButtonAttribute, of: window)
            }
            if prefs.showQuitButton {
                ToshTrafficLightButton(kind: .quit, diameter: 13, showsGlyph: hovering, label: "Quit \(window.appName)") {
                    model.quit(window)
                }
            }
        }
        .opacity(prefs.disableMouse ? 0 : 1)
        .allowsHitTesting(!prefs.disableMouse)
    }

    private func pinButton(for window: WindowInfo) -> some View {
        let bid = window.bundleID
        let isPinned = window.isPinned(in: prefs.pinnedBundleIDs)
        return Button {
            guard let bid else { return }
            if isPinned { prefs.pinnedBundleIDs.remove(bid) }
            else { prefs.pinnedBundleIDs.insert(bid) }
        } label: {
            Image(systemName: isPinned ? "pin.fill" : "pin")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isPinned ? prefs.accent.color : Color.white.opacity(0.75))
                .frame(width: 18, height: 18)
                .background(Circle().fill(Color.black.opacity(0.35)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isPinned ? "Unpin app" : "Pin app")
        .opacity(prefs.disableMouse ? 0 : 1)
        .allowsHitTesting(!prefs.disableMouse)
    }

    private var gridColumns: [GridItem] {
        let n = PickerLayout.gridColumns(configured: prefs.gridColumns, count: model.windows.count)
        return Array(repeating: GridItem(.flexible(), spacing: PickerLayout.gridSpacing), count: n)
    }

    private func tile(window: WindowInfo, index: Int, thumbHeight: CGFloat? = nil) -> some View {
        let selected = index == model.selected
        let hovered = hoveredID == window.id
        let icon = appIcon(for: window)

        return VStack(alignment: .leading, spacing: PickerLayout.tileTitleSpacing) {
            ZStack {
                Color.black.opacity(0.22)
                if prefs.capturesWindows, let img = model.thumbnails[window.id] {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .padding(6)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.opacity)
                } else if let icon {
                    Image(nsImage: icon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 56, height: 56)
                        .opacity(0.55)
                        .scaleEffect(selected ? 1.05 : 1.0)
                        .animation(switcherAnimation(.spring(response: 0.20, dampingFraction: 0.82)), value: selected)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: thumbHeight ?? (prefs.capturesWindows ? prefs.thumbnailHeight : SwitchPreferences.compactThumbnailHeight)
                * PickerLayout.tileScale(configured: prefs.gridColumns, count: model.windows.count))
            .clipShape(RoundedRectangle(cornerRadius: max(cardRadius - PickerLayout.tilePadding, 4), style: .continuous))
            .overlay(alignment: .topLeading) {
                if prefs.showStoplights && !window.isWindowless {
                    stoplights(for: window).padding(7)
                }
            }
            .overlay(alignment: .topTrailing) {
                if !window.isWindowless && (window.isPinned(in: prefs.pinnedBundleIDs) || hovered) {
                    pinButton(for: window).padding(7)
                }
            }
            .animation(switcherAnimation(.easeOut(duration: 0.18)), value: model.thumbnails[window.id] != nil)
            .overlay(alignment: .bottomLeading) {
                if let icon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: prefs.appIconSize, height: prefs.appIconSize)
                        .overlay(alignment: .topTrailing) { dockBadge(for: window) }
                        .scaleEffect(selected ? 1.06 : 1.0)
                        .shadow(color: .black.opacity(0.35), radius: 4, x: 0, y: 1)
                        .padding(7)
                        .animation(switcherAnimation(.spring(response: 0.20, dampingFraction: 0.82)), value: selected)
                }
            }
            .overlay(alignment: .bottomTrailing) { windowBadge(for: window).padding(7) }

            HStack(spacing: 6) {
                let titleFirst = prefs.showTitleFirst && !window.title.isEmpty
                Text(titleFirst ? window.title : window.appName)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if !window.title.isEmpty {
                    Text("·")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                    Text(titleFirst ? window.appName : window.title)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(height: PickerLayout.tileTitleHeight)
            .padding(.horizontal, 2)
        }
        .padding(PickerLayout.tilePadding)
        .background { ToshCardGlass(shape: RoundedRectangle(cornerRadius: cardRadius, style: .continuous)) }
        .modifier(SelectionChrome(selected: selected, hovered: hovered, cornerRadius: cardRadius, accent: prefs.accent.color, namespace: selectionNS, selectedValue: model.selected, animated: animationsEnabled))
        .contentShape(Rectangle())
        .onHover { handleHover($0, windowID: window.id, index: index) }
        .onTapGesture { handleTap(index: index) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { handleTap(index: index) }
    }

    private func listRow(window: WindowInfo, index: Int) -> some View {
        let selected = index == model.selected
        let hovered = hoveredID == window.id
        let icon = appIcon(for: window)

        return HStack(spacing: 11) {
            ZStack {
                if let icon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: prefs.appIconSize, height: prefs.appIconSize)
                        .overlay(alignment: .topTrailing) { dockBadge(for: window) }
                        .scaleEffect(selected ? 1.08 : 1.0)
                        .animation(switcherAnimation(.spring(response: 0.20, dampingFraction: 0.82)), value: selected)
                } else {
                    Color.clear.frame(width: prefs.appIconSize, height: prefs.appIconSize)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                let titleFirst = prefs.showTitleFirst && !window.title.isEmpty
                Text(titleFirst ? window.title : window.appName)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if !window.title.isEmpty {
                    Text(titleFirst ? window.appName : window.title)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            if !isSpaceMode && prefs.showStoplights && prefs.verticalShowStoplights && !window.isWindowless {
                stoplights(for: window)
                    .opacity(hovered ? 1 : 0.45)
            }
            if !isSpaceMode && !window.isWindowless && (window.isPinned(in: prefs.pinnedBundleIDs) || hovered) {
                pinButton(for: window)
                    .opacity(hovered ? 1 : 0.8)
            }
            if isSpaceMode {
                if !window.isCrossSpace {
                    capsuleBadge("CURRENT")
                }
            } else {
                windowBadge(for: window)
            }
            if prefs.capturesWindows && prefs.verticalShowPreview {
                Group {
                    if let img = model.thumbnails[window.id] {
                        Image(nsImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 88, height: 50)
                    } else {
                        Color.black.opacity(0.22)
                            .frame(width: 88, height: 50)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
        }
        .padding(.horizontal, 10)
        .frame(height: PickerLayout.listRowHeight(preview: prefs.capturesWindows && prefs.verticalShowPreview, icon: prefs.appIconSize))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { ToshCardGlass(shape: RoundedRectangle(cornerRadius: rowRadius, style: .continuous)) }
        .modifier(SelectionChrome(selected: selected, hovered: hovered, cornerRadius: rowRadius, accent: prefs.accent.color, namespace: selectionNS, selectedValue: model.selected, animated: animationsEnabled))
        .contentShape(Rectangle())
        .onHover { handleHover($0, windowID: window.id, index: index) }
        .onTapGesture { handleTap(index: index) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { handleTap(index: index) }
    }

    @ViewBuilder
    private func dockBadge(for window: WindowInfo) -> some View {
        if !isSpaceMode, prefs.showDockBadges, let id = window.bundleID, let badge = model.dockBadges[id] {
            Text(badge)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 4)
                .frame(minWidth: 16, minHeight: 16)
                .background(Capsule().fill(Color(nsColor: .systemRed)))
                .offset(x: 5, y: -5)
        }
    }

    private func appIcon(for window: WindowInfo) -> NSImage? {
        let key = window.bundleID ?? "pid:\(window.pid)"
        if let cached = Self.iconCache[key] { return cached }
        // By bundle first: Steam's windows belong to its icon-less helper (#206).
        let app = window.bundleID.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first }
        guard let icon = (app ?? NSRunningApplication(processIdentifier: window.pid))?.icon else { return nil }
        if Self.iconCache.count > 256 { Self.iconCache.removeAll() }
        Self.iconCache[key] = icon
        return icon
    }

    private static var iconCache: [String: NSImage] = [:]
}

extension SwitchView {
    fileprivate var headlessCard: some View {
        ZStack {
            if let window = model.currentWindow {
                headlessContent(window)
                    .id(window.id)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
            } else {
                emptyState
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { handleTap(index: model.selected) }
        .animation(switcherAnimation(.snappy(duration: 0.18)), value: model.currentWindow?.id)
    }

    fileprivate func headlessContent(_ window: WindowInfo) -> some View {
        let icon = appIcon(for: window)
        let titleFirst = prefs.showTitleFirst && !window.title.isEmpty
        let primary = titleFirst ? window.title : window.appName
        let secondary = titleFirst ? window.appName : window.title
        return VStack(spacing: 16) {
            ZStack(alignment: .topLeading) {
                Group {
                    if let icon {
                        Image(nsImage: icon)
                            .resizable()
                            .interpolation(.high)
                    } else {
                        Image(systemName: "app.dashed")
                            .resizable()
                            .scaledToFit()
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: PickerLayout.headlessIcon, height: PickerLayout.headlessIcon)
                .shadow(color: .black.opacity(0.4), radius: 12, y: 6)
                .overlay(alignment: .topTrailing) { dockBadge(for: window) }
                if prefs.showStoplights && !window.isWindowless {
                    stoplights(for: window).padding(8)
                }
            }
            .frame(width: PickerLayout.headlessIcon, height: PickerLayout.headlessIcon)
            HStack(spacing: 6) {
                Text(primary)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if !secondary.isEmpty {
                    Text("·")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.tertiary)
                    Text(secondary)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 32)
            .frame(maxWidth: .infinity)
            .background { ToshCardGlass(shape: Capsule(), flat: Color.white.opacity(0.08)) }
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
            .overlay(alignment: .trailing) { windowBadge(for: window).padding(.trailing, 8) }
        }
        .padding(.horizontal, 20)
    }
}

private struct SelectionChrome: ViewModifier {
    let selected: Bool
    let hovered: Bool
    let cornerRadius: CGFloat
    let accent: Color
    let namespace: Namespace.ID
    let selectedValue: Int
    let animated: Bool

    func body(content: Content) -> some View {
        content
            .background(
                // Clipping at the row level hides the matched-geometry fill while it slides between rows, so the rounding lives on the fills themselves (#133).
                ZStack {
                    if hovered && !selected {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                    }
                    if selected {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(accent.opacity(0.32))
                            .matchedGeometryEffect(id: "selectionBG", in: namespace)
                    }
                }
            )
            .overlay(
                ZStack {
                    if selected {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .stroke(accent, lineWidth: 1.5)
                            .matchedGeometryEffect(id: "selectionRing", in: namespace)
                    }
                }
            )
            .animation(animated ? .spring(response: 0.22, dampingFraction: 0.85) : nil, value: selectedValue)
            .animation(animated ? .easeOut(duration: 0.10) : nil, value: hovered)
    }
}

extension WindowInfo {
    /// The state a tile or row shows as a badge, also read out to VoiceOver.
    var badgeText: String? {
        if isMinimized { return "MINIMIZED" }
        if isHidden { return "HIDDEN" }
        if isWindowless { return "NO WINDOWS" }
        guard isCrossSpace else { return nil }
        return spaceLabel?.uppercased() ?? "OTHER SPACE"
    }
}

private struct BentoFlow: Layout {
    let frames: [CGRect]
    let size: CGSize

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, subview) in subviews.enumerated() where frames.indices.contains(index) {
            let frame = frames[index]
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: frame.width, height: frame.height)
            )
        }
    }
}
