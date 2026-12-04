import SwiftUI

struct PickerAccessoryState: Equatable {
    var search: Bool
    var tabs: Bool
    var launcher: Bool
}

extension AnyTransition {
    static var pickerAccessory: AnyTransition {
        .asymmetric(
            insertion: .offset(y: 28).combined(with: .scale(scale: 0.96, anchor: .bottom)).combined(with: .opacity),
            removal: .offset(y: 16).combined(with: .opacity)
        )
    }
}

struct PickerSearchBar: View {
    @EnvironmentObject var model: SwitchModel
    @ObservedObject private var prefs = SwitchPreferences.shared

    private var resultText: String {
        let count = model.tabWidgetActive ? model.filteredTabCards.count : model.filteredWindows.count
        switch count {
        case 0: return "No matches"
        case 1: return "1 result"
        default: return "\(count) results"
        }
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
            Text(resultText)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.58))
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
                forceOpaque: prefs.glassBase == .solid,
                frosted: prefs.glassBase == .frosted,
                strength: 0.62
            )
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Search")
        .accessibilityValue(model.filterText)
    }
}

struct TabStripBase: View {
    @EnvironmentObject var model: SwitchModel
    @ObservedObject private var prefs = SwitchPreferences.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var animated: Bool { !prefs.disableAnimations && !reduceMotion }

    var body: some View {
        let tabs = model.stripTabs
        let shape = RoundedRectangle(cornerRadius: prefs.baseCornerRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 5) {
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
        .padding(.vertical, 9)
        .frame(height: PickerLayout.tabStripHeight, alignment: .top)
        .frame(maxWidth: .infinity)
        .background {
            BlackGlassSurface(
                shape: shape,
                hold: 0,
                featherEnd: 0.30,
                tint: Color.black.opacity(0.10),
                edge: .top,
                readability: 0,
                forceOpaque: prefs.glassBase == .solid,
                frosted: prefs.glassBase == .frosted,
                strength: 0.85
            )
        }
    }

    private func chip(_ tab: PickerTab, focused: Bool) -> some View {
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
}
