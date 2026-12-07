import SwiftUI

extension AnyTransition {
    static func pickerAccessory(edge: VerticalEdge, animation: Animation?) -> AnyTransition {
        let offset: CGFloat = edge == .top ? -28 : 28
        let anchor: UnitPoint = edge == .top ? .top : .bottom
        return AnyTransition.asymmetric(
            insertion: .offset(y: offset).combined(with: .scale(scale: 0.96, anchor: anchor)).combined(with: .opacity),
            removal: .offset(y: offset * 0.6).combined(with: .opacity)
        )
        .animation(animation)
    }
}

struct PickerSearchBar: View {
    @EnvironmentObject var model: SwitchModel
    @ObservedObject private var prefs = SwitchPreferences.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var resultCount: Int {
        model.tabWidgetActive ? model.filteredTabCards.count : model.filteredWindows.count
    }

    private var countBadge: some View {
        let animated = !prefs.effectiveDisableAnimations && !reduceMotion
        return Text("\(resultCount)")
            .font(.system(size: 19, weight: .heavy, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(Color.white.opacity(resultCount == 0 ? 0.45 : 0.97))
            .contentTransition(.numericText())
            .animation(animated ? .snappy(duration: 0.2) : nil, value: resultCount)
            .padding(.horizontal, 13)
            .frame(minWidth: 42, minHeight: 34)
            .background(Capsule().fill(Color.white.opacity(0.13)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8))
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: min(prefs.baseCornerRadius, 30), style: .continuous)
        HStack(spacing: 14) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.74))
            HStack(spacing: 1.5) {
                Text(model.filterText)
                    .font(.system(size: 27, weight: .medium))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .truncationMode(.head)
                SearchCaret(color: prefs.accent.color, blinks: model.showsSearchBar && !prefs.effectiveDisableAnimations, text: model.filterText)
            }
            Spacer(minLength: 12)
            trailing
        }
        .padding(.horizontal, 24)
        .frame(height: PickerLayout.searchBarHeight)
        .frame(maxWidth: .infinity)
        .background {
            BlackGlassSurface(
                shape: shape,
                hold: 0,
                featherEnd: 1.0,
                tint: Color.black.opacity(0.18),
                edge: .bottom,
                readability: 0,
                forceOpaque: prefs.effectiveGlassBase == .solid,
                frosted: prefs.effectiveGlassBase == .frosted,
                strength: 0.62
            )
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Search")
        .accessibilityValue(accessibilityValue)
    }

    private var accessibilityValue: String {
        let base = "\(model.filterText), \(resultCount) results"
        guard let hit = model.launcherHit else { return base }
        return base + ", Return will \(hit.verb.lowercased()) \(hit.target)"
    }

    @ViewBuilder
    private var trailing: some View {
        if let hit = model.launcherHit {
            LauncherChip(hit: hit)
        } else {
            countBadge
        }
    }
}

struct SearchCaret: View {
    let color: Color
    let blinks: Bool
    let text: String
    var height: CGFloat = 30
    @State private var shown = true

    private struct Drive: Equatable {
        let text: String
        let blinks: Bool
    }

    var body: some View {
        RoundedRectangle(cornerRadius: 1.25, style: .continuous)
            .fill(color)
            .frame(width: 2.5, height: height)
            .opacity(shown ? 1 : 0)
            .task(id: Drive(text: text, blinks: blinks)) {
                shown = true
                guard blinks else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 530_000_000)
                    guard !Task.isCancelled else { return }
                    shown.toggle()
                }
            }
            .accessibilityHidden(true)
    }
}

struct TabStripBase: View {
    @EnvironmentObject var model: SwitchModel
    @ObservedObject private var prefs = SwitchPreferences.shared
    @ObservedObject private var images = TabImageCache.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let fade: CGFloat = 22
    private static let thumbWidth: CGFloat = 100
    private static let thumbHeight: CGFloat = 58

    private var animated: Bool { !prefs.effectiveDisableAnimations && !reduceMotion }
    private var showsPictures: Bool { prefs.capturesWindows }

    private var contextIcon: NSImage? {
        guard model.zone == .tabs, model.filterText.isEmpty, let window = model.currentWindow else { return nil }
        return AppIcons.icon(bundleID: window.bundleID, pid: window.pid)
    }

    var body: some View {
        let tabs = model.stripTabs
        let shape = RoundedRectangle(cornerRadius: prefs.baseCornerRadius, style: .continuous)
        Group {
            if tabs.isEmpty {
                emptyState
            } else {
                tabList(tabs)
            }
        }
        .padding(.vertical, showsPictures ? 6 : 9)
        .frame(height: PickerLayout.tabStripHeight)
        .frame(maxWidth: .infinity)
        .clipShape(shape)
        .background {
            BlackGlassSurface(
                shape: shape,
                hold: 0,
                featherEnd: 0.30,
                tint: Color.black.opacity(0.10),
                edge: .top,
                readability: 0,
                forceOpaque: prefs.effectiveGlassBase == .solid,
                frosted: prefs.effectiveGlassBase == .frosted,
                strength: 0.85
            )
        }
    }

    private var emptyState: some View {
        HStack(spacing: 10) {
            if let icon = contextIcon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 22, height: 22)
            }
            Text(model.tabsLoading ? "Looking for tabs…" : "No tabs here")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
            if model.tabsLoading {
                ProgressView().controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var edgeFade: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: Self.fade)
            Rectangle().fill(Color.black)
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: Self.fade)
        }
    }

    private func tabList(_ tabs: [PickerTab]) -> some View {
        VStack(alignment: .leading, spacing: showsPictures ? 4 : 5) {
            HStack(spacing: 6) {
                if let icon = contextIcon {
                    Image(nsImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 15, height: 15)
                }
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
                    LazyHStack(spacing: showsPictures ? 8 : 6) {
                        ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                            let focused = model.zone == .tabs && model.tabSelected == index
                            Group {
                                if showsPictures {
                                    pictureChip(tab, focused: focused)
                                } else {
                                    capsuleChip(tab, focused: focused)
                                }
                            }
                            .id(tab.id)
                        }
                    }
                    .padding(.horizontal, Self.fade)
                    .padding(.vertical, 2)
                }
                .mask { edgeFade }
                .onChange(of: model.tabSelected) { _, new in
                    guard model.zone == .tabs, tabs.indices.contains(new) else { return }
                    withAnimation(animated ? .easeInOut(duration: 0.18) : nil) {
                        proxy.scrollTo(tabs[new].id, anchor: .center)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func chipIcon(_ tab: PickerTab, size: CGFloat) -> some View {
        if let icon = AppIcons.icon(bundleID: tab.bundleID, pid: tab.pid) {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        } else {
            Image(systemName: tab.symbol)
        }
    }

    @ViewBuilder
    private func thumbnail(_ tab: PickerTab, photo: NSImage?) -> some View {
        ZStack {
            Color.black.opacity(0.22)
            if let photo {
                Image(nsImage: photo)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: Self.thumbWidth, height: Self.thumbHeight, alignment: .top)
                    .clipped()
            } else if let icon = AppIcons.icon(bundleID: tab.bundleID, pid: tab.pid) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 30, height: 30)
                    .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
            } else {
                Image(systemName: tab.symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: Self.thumbWidth, height: Self.thumbHeight)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(alignment: .topLeading) {
            if tab.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.92))
                    .frame(width: 16, height: 16)
                    .background(Circle().fill(Color.black.opacity(0.55)))
                    .padding(4)
            }
        }
        .overlay(alignment: .topTrailing) {
            if tab.isCurrent {
                Circle()
                    .fill(prefs.accent.color)
                    .frame(width: 7, height: 7)
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.45), lineWidth: 0.8))
                    .padding(5)
            }
        }
    }

    private func pictureChip(_ tab: PickerTab, focused: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        let photo = images.image(for: tab.imageKey)
        return Button {
            model.activateTab(tab)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                thumbnail(tab, photo: photo)
                HStack(spacing: 5) {
                    chipIcon(tab, size: 12)
                    Text(tab.title.isEmpty ? tab.appName : tab.title).lineLimit(1)
                }
                .font(.system(size: 10.5, weight: focused ? .bold : .medium))
                .foregroundStyle(.primary)
                .frame(width: Self.thumbWidth, alignment: .leading)
            }
            .padding(6)
            .background {
                ZStack {
                    ToshCardGlass(shape: shape, interactive: true, flat: Color.white.opacity(0.08))
                    if focused { shape.fill(prefs.accent.color.opacity(0.30)) }
                }
            }
            .overlay(shape.strokeBorder(focused ? prefs.accent.color : Color.clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .help([tab.appName, tab.detail].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
        .accessibilityLabel(tab.title.isEmpty ? tab.appName : tab.title)
    }

    private func capsuleChip(_ tab: PickerTab, focused: Bool) -> some View {
        Button {
            model.activateTab(tab)
        } label: {
            HStack(spacing: 6) {
                chipIcon(tab, size: 15)
                Text(tab.title.isEmpty ? tab.appName : tab.title).lineLimit(1)
                if tab.isCurrent {
                    Circle().fill(prefs.accent.color).frame(width: 5, height: 5)
                }
            }
            .font(.system(size: 11, weight: focused ? .bold : .medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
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
}
