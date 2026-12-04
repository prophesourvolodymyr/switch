import AppKit
import SwiftUI

struct SettingsRootView: View {
    let hostService: ControlHostService?
    let initialPage: SettingsPage
    @ObservedObject private var prefs = SwitchPreferences.shared

    var body: some View {
        SettingsWindowContent(hostService: hostService, initialPage: initialPage, prefs: prefs)
            .toshSurfaceMode(reduceTransparency: false, reducedMotion: prefs.disableAnimations)
            .preferredColorScheme(.dark)
    }
}

private struct SettingsWindowContent: View {
    let hostService: ControlHostService?
    @ObservedObject var prefs: SwitchPreferences
    @ObservedObject private var router = SettingsRouter.shared
    @State private var navigation: SettingsNavigation
    @State private var layout: SettingsSidebarLayout
    @State private var drag: SidebarDrag?
    @State private var edgeHovering = false
    @Environment(\.toshSurfaceMode) private var mode

    private struct SidebarDrag {
        var startWidth: CGFloat
        var translation: CGFloat = 0
    }

    init(hostService: ControlHostService?, initialPage: SettingsPage, prefs: SwitchPreferences) {
        self.hostService = hostService
        self.prefs = prefs
        _navigation = State(initialValue: SettingsNavigation(page: initialPage))
        _layout = State(initialValue: SettingsSidebarLayout(defaults: .standard))
    }

    var body: some View {
        GeometryReader { proxy in
            let inset = SettingsStyle.sidebarInset
            let limit = SettingsSidebarLayout.limit(availableWidth: proxy.size.width, inset: inset)
            let width = drag.map {
                min(SettingsSidebarLayout.liveWidth(startWidth: $0.startWidth, translation: $0.translation), limit)
            } ?? layout.effectiveWidth(availableWidth: proxy.size.width, inset: inset)
            let panelFrame = CGRect(
                x: inset,
                y: SettingsStyle.titleBarZone,
                width: width,
                height: max(proxy.size.height - SettingsStyle.titleBarZone - inset, 0)
            )
            ZStack(alignment: .topLeading) {
                ToshBlackGlassBase(
                    accent: navigation.page.family.color,
                    cutout: ToshBaseCutout(
                        frame: layout.isVisible || mode.reduceMotion ? panelFrame : panelFrame.offsetBy(dx: -(width + inset * 2), dy: 0),
                        cornerRadius: SettingsStyle.sidebarRadius,
                        opacity: layout.isVisible ? 1 : 0
                    )
                )
                HStack(alignment: .top, spacing: 0) {
                    sidebarSlot(width: width)
                    content
                }
                if !layout.isVisible {
                    SettingsSidebarToggle(isVisible: false, action: toggleSidebar)
                        .padding(.leading, SettingsStyle.toggleLeading)
                        .padding(.top, 1)
                        .transition(.opacity)
                }
                ToshWindowControls()
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .ignoresSafeArea()
        .environment(\.settingsAccent, prefs.accent.color)
        .animation(mode.reduceMotion ? SettingsMotion.reducedFade : SettingsMotion.fade, value: navigation.page)
        .onChange(of: layout) { _, value in value.save(to: .standard) }
        .onChange(of: router.requestedPage) { _, page in
            guard let page else { return }
            navigation.select(.page(page))
            router.requestedPage = nil
        }
    }

    private var sidebarAnimation: Animation {
        mode.reduceMotion ? SettingsMotion.reducedFade : SettingsMotion.morph
    }

    private func toggleSidebar() {
        withAnimation(sidebarAnimation) { layout.toggle() }
        AccessibilityNotification.Announcement(layout.isVisible ? "Sidebar shown" : "Sidebar hidden").post()
    }

    @ViewBuilder
    private func sidebarSlot(width: CGFloat) -> some View {
        let inset = SettingsStyle.sidebarInset
        let visible = layout.isVisible
        let closing = drag.map { SettingsSidebarLayout.wouldClose(startWidth: $0.startWidth, translation: $0.translation) } ?? false
        SettingsSidebar(navigation: $navigation, width: width, onToggle: toggleSidebar)
            .overlay(alignment: .trailing) { edgeHandle(width: width) }
            .padding(.leading, inset)
            .padding(.top, SettingsStyle.titleBarZone)
            .padding(.bottom, inset)
            .offset(x: visible || mode.reduceMotion ? 0 : -(width + inset * 2))
            .frame(width: visible ? width + inset * 2 : 0, alignment: .leading)
            .transaction { transaction in
                if mode.reduceMotion { transaction.animation = nil }
            }
            .opacity(visible ? (closing ? 0.45 : 1) : 0)
            .allowsHitTesting(visible)
            .disabled(!visible)
            .accessibilityHidden(!visible)
    }

    private func edgeHandle(width: CGFloat) -> some View {
        SidebarEdgeHandle(
            onBegin: { drag = SidebarDrag(startWidth: width) },
            onDrag: { drag?.translation = $0 },
            onEnd: { translation in
                if let start = drag?.startWidth {
                    if SettingsSidebarLayout.wouldClose(startWidth: start, translation: translation) {
                        withAnimation(sidebarAnimation) { layout.endDrag(startWidth: start, translation: translation) }
                    } else {
                        layout.endDrag(startWidth: start, translation: translation)
                    }
                }
                drag = nil
            },
            onReset: {
                drag = nil
                layout.resetWidth()
            }
        )
        .frame(width: 12)
        .overlay {
            if edgeHovering || drag != nil {
                Capsule()
                    .fill(Color.white.opacity(drag == nil ? 0.38 : 0.7))
                    .frame(width: 3)
                    .padding(.vertical, 28)
                    .allowsHitTesting(false)
            }
        }
        .offset(x: 6)
        .onHover { edgeHovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sidebar width")
        .accessibilityValue("\(Int(width)) points")
        .accessibilityAdjustableAction { direction in
            let step = SettingsSidebarLayout.keyboardStep
            layout.adjust(by: direction == .increment ? step : -step)
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: SettingsStyle.titleBarZone)
            ZStack(alignment: .topLeading) {
                page
                    .id(navigation.page)
                    .transition(.opacity)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 12)
                    Rectangle()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onExitCommand {
            if navigation.page == .marketplace {
                navigation.marketplace.goBack()
            }
        }
    }

    @ViewBuilder
    private var page: some View {
        switch navigation.page {
        case .marketplace:
            MarketplaceWorkspaceContent(state: $navigation.marketplace)
        default:
            SettingsView(page: navigation.page, hostService: hostService)
        }
    }
}

struct SettingsPageLayout<Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SettingsStyle.sectionSpacing) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.system(size: 32, weight: .heavy))
                        .foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                    Text(subtitle)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(SettingsStyle.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                content
            }
            .padding(.horizontal, SettingsStyle.margin)
            .padding(.top, 14)
            .padding(.bottom, 32)
            .frame(maxWidth: SettingsStyle.contentWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
    }
}
