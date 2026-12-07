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
    static let tileTitleHeight: CGFloat = 22
    /// A tile's height beyond its thumbnail.
    static let tileExtraHeight = tilePadding * 2 + tileTitleSpacing + tileTitleHeight
    static let launcherHeight: CGFloat = 64
    static let launcherGap: CGFloat = 10
    static let headlessWidth: CGFloat = 300
    static let headlessHeight: CGFloat = 276
    static let headlessIcon: CGFloat = 132
    static let widgetGrabberHeight: CGFloat = 22
    static let widgetWidth: CGFloat = 320
    static let tabStripCompactHeight: CGFloat = 64
    static let tabStripPictureHeight: CGFloat = 122
    @MainActor static var tabStripHeight: CGFloat {
        SwitchPreferences.shared.capturesWindows ? tabStripPictureHeight : tabStripCompactHeight
    }
    static let searchBarHeight: CGFloat = 62
}

struct SwitchView: View {
    @EnvironmentObject var model: SwitchModel
    @ObservedObject private var prefs = SwitchPreferences.shared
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
    private var animationsEnabled: Bool { !prefs.effectiveDisableAnimations && !reduceMotion }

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
            if model.tabWidgetActive {
                TabWidgetGrid()
            } else if prefs.pickerStyle == .headless && !prefs.widgetMode {
                headlessCard
            } else {
                grid
            }
        }
        .frame(width: model.mainSize.width, height: model.mainSize.height)
        .clipShape(baseShape)
        .background {
            BlackGlassSurface(
                shape: baseShape,
                look: prefs.backgroundBlur.look,
                forceOpaque: prefs.effectiveGlassBase == .solid,
                frosted: prefs.effectiveGlassBase == .frosted
            )
        }
    }

    private var showsTabs: Bool { model.showsTabStrip && !prefs.widgetMode }

    private var accessoryAnimation: Animation? {
        switcherAnimation(.spring(response: 0.34, dampingFraction: 0.84))
    }

    var body: some View {
        ZStack(alignment: .top) {
            pickerStack
                .blur(radius: model.naming == nil ? 0 : 4)
                .opacity(model.naming == nil ? 1 : 0.6)
                .allowsHitTesting(model.naming == nil)
                .animation(switcherAnimation(.easeOut(duration: 0.2)), value: model.naming == nil)
            if let session = model.naming {
                NamingPopup(session: session)
                    .transition(.opacity)
            }
            if let toast = model.savedToast {
                SavedToast(text: toast)
                    .padding(.bottom, 18)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .frame(width: model.panelSize.width, height: model.panelSize.height, alignment: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .coordinateSpace(name: "picker")
        .onPreferenceChange(SelectedCardFrameKey.self) { model.selectedCardFrame = $0 }
        .animation(switcherAnimation(.spring(response: 0.3, dampingFraction: 0.85)), value: model.savedToast)
    }

    private var pickerStack: some View {
        VStack(spacing: PickerLayout.launcherGap) {
            if model.searchBarReserved {
                PickerSearchBar()
                    .opacity(model.showsSearchBar ? 1 : 0)
                    .animation(switcherAnimation(.easeOut(duration: 0.16)), value: model.showsSearchBar)
                    .transition(.pickerAccessory(edge: .top, animation: accessoryAnimation))
            }
            mainBase
            if showsTabs { TabStripBase().transition(.pickerAccessory(edge: .bottom, animation: accessoryAnimation)) }
            if model.showsLauncher { LauncherStrip().transition(.pickerAccessory(edge: .bottom, animation: accessoryAnimation)) }
        }
        .frame(width: model.panelSize.width, height: model.panelSize.height, alignment: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .onChange(of: model.visible) { _, isVisible in
            hoveredID = nil
            if isVisible {
                openMouseLocation = NSEvent.mouseLocation
                hasMouseMovedSinceOpen = false
                lastSelectionFromMouse = false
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

    private static func headerID(_ section: PickerSection) -> String {
        "section-\(section.key.id)"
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
                            listContent(list)
                        } else {
                            gridContent(list)
                        }
                    }
                    // Initial too: the ScrollView is rebuilt each arm in the same update that sets the selection.
                    .onChange(of: model.selected, initial: true) { old, new in
                        // Skip auto-scroll when selection came from mouse hover;
                        // user is already looking at where they're pointing.
                        if lastSelectionFromMouse {
                            lastSelectionFromMouse = false
                            return
                        }
                        let cur = model.filteredWindows
                        guard cur.indices.contains(new) else { return }
                        withAnimation(switcherAnimation(.easeInOut(duration: 0.14))) {
                            if new < old, let section = model.sections.last(where: { $0.hasTitle && $0.range.lowerBound == new }) {
                                proxy.scrollTo(Self.headerID(section), anchor: nil)
                            } else {
                                // nil anchor: the least scroll that shows the whole row.
                                proxy.scrollTo(cur[new].id, anchor: nil)
                            }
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

    private func listContent(_ list: [WindowInfo]) -> some View {
        let sections = model.sections
        let style = tileStyle
        return LazyVStack(spacing: PickerLayout.listRowSpacing) {
            if sections.isEmpty {
                ForEach(Array(list.enumerated()), id: \.element.id) { idx, w in
                    boxedRow(w, index: idx, style: style)
                }
            } else {
                ForEach(Array(sections.enumerated()), id: \.element.key.id) { sectionIndex, section in
                    if section.hasTitle {
                        PickerSectionHeader(key: section.key)
                            .padding(.top, sectionIndex == 0 ? 0 : PickerGridLayout.sectionGap - PickerLayout.listRowSpacing)
                            .padding(.bottom, PickerGridLayout.headerGap - PickerLayout.listRowSpacing)
                            .id(Self.headerID(section))
                    }
                    ForEach(section.range, id: \.self) { idx in
                        if list.indices.contains(idx) {
                            boxedRow(list[idx], index: idx, style: style)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 1) // room for the selection ring's stroke
    }

    private func gridContent(_ list: [WindowInfo]) -> some View {
        let layout = model.gridLayout(for: list, contentWidth: model.bentoContentWidth, columns: model.bentoColumns)
        let sections = model.sections
        let style = tileStyle
        return PickerFlow(frames: layout.allFrames, size: layout.contentSize) {
            ForEach(layout.headers) { header in
                if sections.indices.contains(header.section) {
                    PickerSectionHeader(key: sections[header.section].key)
                        .id(Self.headerID(sections[header.section]))
                }
            }
            ForEach(Array(list.enumerated()), id: \.element.id) { idx, w in
                boxedTile(
                    w,
                    index: idx,
                    thumbHeight: layout.thumbHeights.indices.contains(idx) ? layout.thumbHeights[idx] : CGFloat(prefs.thumbnailHeight),
                    style: style
                )
            }
        }
        .frame(width: layout.contentSize.width, height: layout.contentSize.height)
        .padding(.horizontal, PickerLayout.gridHorizontalPadding)
        .padding(.top, PickerLayout.gridTopPadding)
        .padding(.bottom, PickerLayout.gridBottomPadding)
    }

    @ViewBuilder
    private var emptyState: some View {
        if !model.suggestions.isEmpty {
            SuggestionList()
        } else {
            plainEmptyState
        }
    }

    @ViewBuilder
    private func cardFrameReporter(selected: Bool) -> some View {
        if selected {
            GeometryReader { proxy in
                Color.clear.preference(key: SelectedCardFrameKey.self, value: proxy.frame(in: .named("picker")))
            }
        }
    }

    private var tileStyle: TileStyle {
        TileStyle(
            capturesWindows: prefs.capturesWindows,
            showStoplights: prefs.showStoplights,
            showQuitButton: prefs.showQuitButton,
            disableMouse: prefs.disableMouse,
            appIconSize: CGFloat(prefs.appIconSize),
            cardRadius: cardRadius,
            accent: prefs.accent.color,
            animated: animationsEnabled,
            showTitleFirst: prefs.showTitleFirst,
            verticalShowStoplights: prefs.verticalShowStoplights,
            verticalShowPreview: prefs.verticalShowPreview,
            showDockBadges: prefs.showDockBadges,
            isSpaceMode: isSpaceMode
        )
    }

    private func tileKey(_ window: WindowInfo, index: Int, thumbHeight: CGFloat, style: TileStyle) -> TileKey {
        TileKey(
            window: window,
            index: index,
            thumbHeight: thumbHeight,
            selected: index == model.selected,
            hovered: hoveredID == window.id,
            pinned: window.isPinned(in: prefs.pinnedBundleIDs),
            thumbnail: model.thumbnails[window.id].map { ObjectIdentifier($0) },
            icon: appIcon(for: window).map { ObjectIdentifier($0) },
            badge: window.bundleID.flatMap { model.dockBadges[$0] },
            style: style
        )
    }

    private func boxedTile(_ window: WindowInfo, index: Int, thumbHeight: CGFloat, style: TileStyle) -> some View {
        TileBox(key: tileKey(window, index: index, thumbHeight: thumbHeight, style: style)) {
            tile(window: window, index: index, thumbHeight: thumbHeight)
        }
        .equatable()
        .id(window.id)
    }

    private func boxedRow(_ window: WindowInfo, index: Int, style: TileStyle) -> some View {
        TileBox(key: tileKey(window, index: index, thumbHeight: 0, style: style)) {
            listRow(window: window, index: index)
        }
        .equatable()
        .id(window.id)
    }

    private var plainEmptyState: some View {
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

    private func tile(window: WindowInfo, index: Int, thumbHeight: CGFloat) -> some View {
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
            .frame(height: thumbHeight)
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

            let titleFirst = prefs.showTitleFirst && !window.title.isEmpty
            TitlePill(
                primary: titleFirst ? window.title : window.appName,
                secondary: window.title.isEmpty ? nil : (titleFirst ? window.appName : window.title),
                active: selected || hovered,
                selected: selected
            )
        }
        .padding(PickerLayout.tilePadding)
        .background { ToshCardGlass(shape: RoundedRectangle(cornerRadius: cardRadius, style: .continuous)) }
        .modifier(SelectionChrome(selected: selected, hovered: hovered, cornerRadius: cardRadius, accent: prefs.accent.color, animated: animationsEnabled))
        .background(cardFrameReporter(selected: selected))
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
            .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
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
        .modifier(SelectionChrome(selected: selected, hovered: hovered, cornerRadius: rowRadius, accent: prefs.accent.color, animated: animationsEnabled))
        .background(cardFrameReporter(selected: selected))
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
        AppIcons.icon(bundleID: window.bundleID, pid: window.pid)
    }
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

struct SelectionChrome: ViewModifier {
    let selected: Bool
    let hovered: Bool
    let cornerRadius: CGFloat
    let accent: Color
    let animated: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background {
                ZStack {
                    shape.fill(Color.primary.opacity(0.06)).opacity(hovered && !selected ? 1 : 0)
                    shape.fill(accent.opacity(0.32)).opacity(selected ? 1 : 0)
                }
            }
            .overlay {
                shape.strokeBorder(accent, lineWidth: 1.5).opacity(selected ? 1 : 0)
            }
            .animation(animated ? .easeOut(duration: 0.12) : nil, value: selected)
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

struct TileStyle: Equatable {
    var capturesWindows: Bool
    var showStoplights: Bool
    var showQuitButton: Bool
    var disableMouse: Bool
    var appIconSize: CGFloat
    var cardRadius: CGFloat
    var accent: Color
    var animated: Bool
    var showTitleFirst: Bool
    var verticalShowStoplights: Bool
    var verticalShowPreview: Bool
    var showDockBadges: Bool
    var isSpaceMode: Bool
}

struct TileKey: Equatable {
    var window: WindowInfo
    var index: Int
    var thumbHeight: CGFloat
    var selected: Bool
    var hovered: Bool
    var pinned: Bool
    var thumbnail: ObjectIdentifier?
    var icon: ObjectIdentifier?
    var badge: String?
    var style: TileStyle
}

struct TileBox<Content: View>: View, Equatable {
    let key: TileKey
    let content: () -> Content

    static func == (lhs: TileBox, rhs: TileBox) -> Bool { lhs.key == rhs.key }

    var body: some View { content() }
}
