import AppKit
import SwiftUI

struct SettingsSidebar: View {
    @Binding var navigation: SettingsNavigation
    let width: CGFloat
    let onToggle: () -> Void
    @Namespace private var selectionSpace
    @FocusState private var isFocused: Bool
    @Environment(\.toshSurfaceMode) private var mode

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            banner
            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 1)
                .padding(.horizontal, 16)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        settingsRows
                        sectionDivider
                        marketplaceSection
                    }
                    .padding(.vertical, 6)
                }
                .scrollIndicators(.hidden)
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 8)
                        Rectangle()
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 16)
                    }
                }
                .focusable()
                .focused($isFocused)
                .focusEffectDisabled()
                .onMoveCommand(perform: move)
                .onKeyPress(.return) {
                    navigation.select(navigation.selectedRow)
                    return .handled
                }
                .onChange(of: navigation.selectedRow) { _, row in
                    withAnimation(mode.reduceMotion ? nil : SettingsMotion.morph) { proxy.scrollTo(row, anchor: .center) }
                }
                .onAppear { proxy.scrollTo(navigation.selectedRow, anchor: .center) }
            }
            .padding(.horizontal, 10)
            MarketplaceAccountCard(account: navigation.marketplace.account) {
                navigation.marketplace.isAccountChooserPresented = true
            }
            .popover(isPresented: $navigation.marketplace.isAccountChooserPresented, arrowEdge: .top) {
                MarketplaceAccountChooser(state: $navigation.marketplace)
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 10)
        }
        .frame(width: width)
        .background { ToshSidebarPanel(cornerRadius: SettingsStyle.sidebarRadius) }
        .animation(mode.reduceMotion ? SettingsMotion.reducedFade : SettingsMotion.morph, value: navigation.selectedRow)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sidebar")
    }

    private var banner: some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 36, height: 36)
                Text("SwitchinTosh")
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("SwitchinTosh")
            Spacer(minLength: 0)
            SettingsSidebarToggle(isVisible: true, action: onToggle)
                .layoutPriority(1)
        }
        .padding(.leading, 20)
        .padding(.trailing, 10)
        .frame(height: 56)
    }

    private var sectionDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.10))
            .frame(height: 1)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
    }

    @ViewBuilder
    private var settingsRows: some View {
        ForEach(Array(SettingsNavigation.groups.enumerated()), id: \.offset) { index, pages in
            if index > 0 {
                Color.clear.frame(height: 6)
            }
            ForEach(pages) { page in
                SettingsSidebarRowButton(
                    title: page.title,
                    symbol: page.symbol,
                    family: page.family,
                    isSelected: navigation.selectedRow == .page(page),
                    namespace: selectionSpace
                ) { choose(.page(page)) }
                .id(SettingsSidebarRow.page(page))
            }
        }
    }

    @ViewBuilder
    private var marketplaceSection: some View {
        let expanded = navigation.isMarketplaceExpanded
        let updates = navigation.marketplace.updateBadgeCount
        SettingsSidebarRowButton(
            title: "Marketplace",
            symbol: "storefront",
            family: .green,
            badge: expanded ? 0 : updates,
            disclosure: expanded,
            namespace: selectionSpace
        ) { choose(.marketplace) }
        .id(SettingsSidebarRow.marketplace)
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
        .accessibilityHint(expanded ? "Shows Discover" : "Shows the Marketplace tabs")
        if expanded {
            SettingsSidebarSearchField(text: Binding(
                get: { navigation.marketplace.searchText },
                set: { navigation.marketplace.setSearchText($0) }
            ))
            .padding(.horizontal, 2)
            .padding(.vertical, 3)
            ForEach(MarketplaceTab.allCases) { tab in
                SettingsSidebarRowButton(
                    title: tab.title,
                    symbol: tab.symbol,
                    family: tab.family,
                    isSelected: navigation.selectedRow == .marketplaceTab(tab),
                    indent: 6,
                    height: 38,
                    badge: tab == .updates ? updates : 0,
                    badgeLabel: tab == .updates && updates > 0 ? "\(updates) updates available" : nil,
                    namespace: selectionSpace
                ) { choose(.marketplaceTab(tab)) }
                .id(SettingsSidebarRow.marketplaceTab(tab))
            }
        }
    }

    private func choose(_ row: SettingsSidebarRow) {
        isFocused = true
        navigation.select(row)
    }

    private func move(_ direction: MoveCommandDirection) {
        switch direction {
        case .up: navigation.move(.previous)
        case .down: navigation.move(.next)
        default: break
        }
    }
}

private struct SettingsSidebarRowButton: View {
    let title: String
    let symbol: String
    let family: ToshIconFamily
    var isSelected = false
    var indent: CGFloat = 0
    var height: CGFloat = 40
    var badge = 0
    var badgeLabel: String?
    var disclosure: Bool?
    let namespace: Namespace.ID
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ToshAppIcon(symbol: symbol, family: family, size: 28)
                Text(title)
                    .font(.system(size: 13.5, weight: isSelected ? .heavy : .semibold))
                    .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.78))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if badge > 0 {
                    SettingsSidebarBadge(count: badge)
                        .layoutPriority(1)
                }
                if let disclosure {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(SettingsStyle.tertiary)
                        .rotationEffect(.degrees(disclosure ? 90 : 0))
                        .layoutPriority(1)
                }
            }
            .padding(.leading, 6 + indent)
            .padding(.trailing, 10)
            .frame(height: height)
            .background {
                if isSelected {
                    ToshSelectionHighlight(namespace: namespace)
                } else if hovering {
                    Capsule().fill(Color.white.opacity(0.06))
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(SettingsPressStyle(scale: 0.97))
        .onHover { hovering = $0 }
        .animation(SettingsMotion.press, value: hovering)
        .accessibilityLabel(badgeLabel.map { "\(title), \($0)" } ?? title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct SettingsSidebarBadge: View {
    let count: Int

    var body: some View {
        Text("\(count)")
            .font(.system(size: 11, weight: .heavy).monospacedDigit())
            .foregroundStyle(SettingsStyle.attention)
            .padding(.horizontal, 6)
            .frame(minWidth: 20, minHeight: 20)
            .background(Capsule().fill(SettingsStyle.attention.opacity(0.2)))
            .accessibilityHidden(true)
    }
}

private struct SettingsSidebarSearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(SettingsStyle.secondary)
                .accessibilityHidden(true)
            TextField("Search Marketplace", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.white)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(SettingsStyle.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 34)
        .toshGlass(in: Capsule(), clear: true, fallback: Color.white.opacity(0.10))
    }
}
