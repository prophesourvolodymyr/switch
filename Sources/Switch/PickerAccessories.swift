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
            Text(model.filterText)
                .font(.system(size: 27, weight: .medium))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .truncationMode(.head)
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(prefs.accent.color)
                .frame(width: 2.5, height: 28)
            Spacer(minLength: 12)
            countBadge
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
        .accessibilityValue("\(model.filterText), \(resultCount) results")
    }
}

struct TabStripBase: View {
    @EnvironmentObject var model: SwitchModel
    @ObservedObject private var prefs = SwitchPreferences.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var animated: Bool { !prefs.effectiveDisableAnimations && !reduceMotion }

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
        .padding(.vertical, 9)
        .frame(height: PickerLayout.tabStripHeight)
        .frame(maxWidth: .infinity)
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

    private func tabList(_ tabs: [PickerTab]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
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
                    HStack(spacing: 6) {
                        ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                            chip(tab, focused: model.zone == .tabs && model.tabSelected == index)
                                .id(tab.id)
                        }
                    }
                    .padding(.horizontal, 22)
                }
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
    private func chipIcon(_ tab: PickerTab) -> some View {
        if let icon = AppIcons.icon(bundleID: tab.bundleID, pid: tab.pid) {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 15, height: 15)
        } else {
            Image(systemName: tab.symbol)
        }
    }

    private func chip(_ tab: PickerTab, focused: Bool) -> some View {
        Button {
            model.activateTab(tab)
        } label: {
            HStack(spacing: 6) {
                chipIcon(tab)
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
