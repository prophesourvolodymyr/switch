import SwiftUI

struct TabWidgetGrid: View {
    @EnvironmentObject var model: SwitchModel
    @ObservedObject private var prefs = SwitchPreferences.shared
    @ObservedObject private var images = TabImageCache.shared
    @State private var hoveredID: String?
    @State private var openMouseLocation: CGPoint = .zero
    @State private var hasMouseMoved = false
    @State private var selectionFromMouse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var animationsEnabled: Bool { !prefs.effectiveDisableAnimations && !reduceMotion }

    private func animation(_ value: Animation) -> Animation? {
        animationsEnabled ? value : nil
    }

    private func sectionID(_ section: PickerSection) -> String {
        "tab-section-\(section.key.id)"
    }

    var body: some View {
        let cards = model.filteredTabCards
        ZStack {
            if cards.isEmpty {
                emptyState
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        content(cards)
                    }
                    .onChange(of: model.tabCardSelected, initial: true) { old, new in
                        if selectionFromMouse {
                            selectionFromMouse = false
                            return
                        }
                        let current = model.filteredTabCards
                        guard current.indices.contains(new) else { return }
                        if model.tabWidgetPreselect {
                            proxy.scrollTo(current[new].id, anchor: .center)
                            return
                        }
                        withAnimation(animation(.easeInOut(duration: 0.14))) {
                            if new < old, let section = model.tabCardSections.first(where: { $0.hasTitle && $0.range.lowerBound == new }) {
                                proxy.scrollTo(sectionID(section), anchor: nil)
                            } else {
                                proxy.scrollTo(current[new].id, anchor: nil)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { openMouseLocation = NSEvent.mouseLocation }
        .onChange(of: model.panelSize) {
            openMouseLocation = NSEvent.mouseLocation
            hasMouseMoved = false
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            if model.tabWidgetLoading {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: model.filterText.isEmpty ? "rectangle.stack" : "magnifyingglass")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.tertiary)
            }
            Text(model.tabWidgetLoading ? "Looking for tabs…" : (model.filterText.isEmpty ? "No tabs or windows" : "No matches"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }

    private func content(_ cards: [TabCard]) -> some View {
        let layout = model.tabGridLayout(contentWidth: model.tabWidgetContentWidth, columns: model.tabWidgetColumns)
        let sections = model.tabCardSections
        return PickerFlow(frames: layout.allFrames, size: layout.contentSize) {
            ForEach(layout.headers) { header in
                if sections.indices.contains(header.section) {
                    PickerSectionHeader(key: sections[header.section].key)
                        .id(sectionID(sections[header.section]))
                }
            }
            ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                cardView(
                    card,
                    index: index,
                    thumbHeight: layout.thumbHeights.indices.contains(index) ? layout.thumbHeights[index] : 150
                )
                .id(card.id)
            }
        }
        .frame(width: layout.contentSize.width, height: layout.contentSize.height)
        .padding(.horizontal, PickerLayout.gridHorizontalPadding)
        .padding(.top, PickerLayout.gridTopPadding)
        .padding(.bottom, PickerLayout.gridBottomPadding)
    }

    private func image(for card: TabCard) -> NSImage? {
        guard prefs.capturesWindows else { return nil }
        if card.isCurrent, let windowID = card.windowID, let live = model.thumbnails[windowID] { return live }
        if let key = card.imageKey { return images.image(for: key) }
        return card.windowID.flatMap { model.thumbnails[$0] }
    }

    private func cardView(_ card: TabCard, index: Int, thumbHeight: CGFloat) -> some View {
        let selected = index == model.tabCardSelected
        let hovered = hoveredID == card.id
        let photo = image(for: card)
        let icon = AppIcons.icon(bundleID: card.bundleID, pid: card.pid)
        let radius = CGFloat(prefs.cardCornerRadius)
        let logoSide = min(max(thumbHeight * 0.58, 44), 88)
        return VStack(alignment: .leading, spacing: PickerLayout.tileTitleSpacing) {
            ZStack {
                Color.black.opacity(0.22)
                if let photo {
                    Image(nsImage: photo)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .padding(6)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.opacity)
                } else if let icon {
                    Image(nsImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: logoSide, height: logoSide)
                        .shadow(color: .black.opacity(0.4), radius: 9, y: 4)
                        .scaleEffect(selected ? 1.05 : 1.0)
                        .animation(animation(.spring(response: 0.20, dampingFraction: 0.82)), value: selected)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: thumbHeight)
            .clipShape(RoundedRectangle(cornerRadius: max(radius - PickerLayout.tilePadding, 4), style: .continuous))
            .animation(animation(.easeOut(duration: 0.18)), value: photo != nil)
            .overlay(alignment: .bottomLeading) {
                if photo != nil, let icon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: prefs.appIconSize, height: prefs.appIconSize)
                        .shadow(color: .black.opacity(0.35), radius: 4, x: 0, y: 1)
                        .padding(7)
                }
            }
            .overlay(alignment: .topTrailing) {
                if card.isCurrent {
                    Text("CURRENT")
                        .font(.system(size: 9, weight: .semibold))
                        .tracking(0.5)
                        .foregroundStyle(Color.white.opacity(0.92))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.black.opacity(0.55)))
                        .padding(7)
                }
            }
            TitlePill(primary: card.title, secondary: card.detail, active: selected || hovered, selected: selected)
        }
        .padding(PickerLayout.tilePadding)
        .background { ToshCardGlass(shape: RoundedRectangle(cornerRadius: radius, style: .continuous)) }
        .modifier(SelectionChrome(
            selected: selected,
            hovered: hovered,
            cornerRadius: radius,
            accent: prefs.accent.color,
            animated: animationsEnabled
        ))
        .contentShape(Rectangle())
        .onHover { handleHover($0, card: card, index: index) }
        .onTapGesture { handleTap(index: index) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel([card.title, card.detail, card.appName].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { handleTap(index: index) }
    }

    private func handleHover(_ hovering: Bool, card: TabCard, index: Int) {
        guard !prefs.disableMouse else { return }
        guard hovering else {
            if hoveredID == card.id { hoveredID = nil }
            return
        }
        if !hasMouseMoved {
            let location = NSEvent.mouseLocation
            if hypot(location.x - openMouseLocation.x, location.y - openMouseLocation.y) < 10 { return }
            hasMouseMoved = true
        }
        hoveredID = card.id
        if !prefs.clickOnly && model.tabCardSelected != index {
            selectionFromMouse = true
            model.hoverTabCard(index)
        }
    }

    private func handleTap(index: Int) {
        guard !prefs.disableMouse else { return }
        selectionFromMouse = true
        model.pickTabCard(index)
    }
}
