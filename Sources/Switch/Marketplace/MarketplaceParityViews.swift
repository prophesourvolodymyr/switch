import SwiftUI

enum MarketplaceProductDetailTab: String, CaseIterable, Hashable, Identifiable {
    case overview
    case ratings
    case updates
    case privacy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: "Overview"
        case .ratings: "Ratings & Reviews"
        case .updates: "What’s New"
        case .privacy: "Privacy & Permissions"
        }
    }
}

struct MarketplaceGlassButtonStyle: ButtonStyle {
    var prominent = false
    var compact = false
    @Environment(\.toshSurfaceMode) private var mode
    @Environment(\.settingsAccent) private var accent
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .bold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, compact ? 12 : 16)
            .frame(height: compact ? 28 : 34)
            .toshGlass(
                in: Capsule(),
                tint: prominent ? accent.opacity(0.6) : nil,
                interactive: true,
                fallback: prominent ? accent.opacity(0.85) : Color.white.opacity(0.12)
            )
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed && !mode.reduceMotion ? 0.96 : 1)
            .animation(
                mode.reduceMotion ? SettingsMotion.reducedFade : SettingsMotion.press,
                value: configuration.isPressed
            )
            .contentShape(Capsule())
    }
}

struct MarketplaceParityHomeSurface: View {
    let tab: MarketplaceTab
    @Binding var state: MarketplacePreviewState

    private var subtitle: String {
        switch tab {
        case .discover: "Editorial picks and public products."
        case .work: "Browse tools for focused work."
        case .play: "Browse apps for downtime and play."
        case .create: "Browse tools for making things."
        case .develop: "Browse tools for building and shipping."
        case .categories: "Browse products by category."
        case .updates: "Review recent release notes."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            MarketplacePageHeader(eyebrow: "Tosh Marketplace", title: tab.title, subtitle: subtitle)
            if !state.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Label("Showing matches for \"\(state.searchText)\"", systemImage: "magnifyingglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(SettingsStyle.secondary)
            }
            switch tab {
            case .discover:
                discover
            case .work, .play, .create, .develop:
                MarketplaceProductSection(title: tab.title, products: state.products(for: tab), state: $state, returnTab: tab)
            case .categories:
                MarketplaceParityCategoriesSurface(state: $state)
            case .updates:
                MarketplaceUpdatesSurface(state: $state)
            }
        }
    }

    private var discover: some View {
        VStack(alignment: .leading, spacing: 28) {
            MarketplaceParityDiscoverHero(state: $state)
            MarketplaceProductSection(title: "Featured", products: state.products(for: .discover), state: $state, returnTab: .discover)
            MarketplaceParityFeaturedRail(state: $state)
        }
    }
}

private struct MarketplaceUpdatesSurface: View {
    @Binding var state: MarketplacePreviewState

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if state.account.isSignedIn {
                availableSection
            } else {
                signInNote
            }
            VStack(alignment: .leading, spacing: 14) {
                MarketplaceParitySectionHeading(title: "Recent updates", subtitle: "Public release notes")
                ForEach(MarketplacePreviewState.updates) { update in
                    if let product = state.product(for: update.productID) {
                        feedRow(update: update, product: product)
                    }
                }
            }
        }
    }

    private var availableSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            MarketplaceParitySectionHeading(
                title: "Available updates",
                subtitle: state.account.updateCount == 0 ? "Everything in your library is up to date." : "Updates for \(state.account.title)’s library"
            )
            ForEach(state.availableUpdates) { app in
                let family = state.product(for: app.id)?.family ?? .blue
                HStack(spacing: 12) {
                    ToshAppIcon(symbol: app.symbol, family: family, size: 40)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.name)
                            .font(.system(size: 14, weight: .heavy))
                            .foregroundStyle(Color.white)
                        Text("v\(app.installedVersion) → v\(app.latestVersion)")
                            .font(.system(size: 12, weight: .semibold).monospacedDigit())
                            .foregroundStyle(SettingsStyle.secondary)
                        if let note = state.releaseNote(for: app) {
                            Text(note)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(SettingsStyle.tertiary)
                        }
                    }
                    Spacer(minLength: 8)
                    Button("Update preview", systemImage: "arrow.triangle.2.circlepath") {
                        state.perform(.update, for: app.id)
                    }
                    .buttonStyle(MarketplaceGlassButtonStyle(prominent: true, compact: true))
                }
                .padding(14)
                .settingsCard(radius: 20)
                if let notice = state.notice, notice.appID == app.id, notice.action == .update {
                    MarketplaceInlineNotice(message: notice.message)
                }
            }
        }
    }

    private var signInNote: some View {
        HStack(spacing: 12) {
            Image(systemName: "person.crop.circle.badge.questionmark")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(SettingsStyle.tertiary)
            Text("Sign in with a test account to see updates for your library. Public release notes stay available below.")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(SettingsStyle.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("Sign in") { state.isAccountChooserPresented = true }
                .buttonStyle(MarketplaceGlassButtonStyle(compact: true))
        }
        .padding(14)
        .settingsCard(radius: 20)
    }

    private func feedRow(update: MarketplaceUpdatePresentation, product: MarketplaceCatalogProduct) -> some View {
        let installed = state.app(for: product.id)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                ToshAppIcon(symbol: product.symbol, family: product.family, size: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text(product.name)
                        .font(.system(size: 14, weight: .heavy))
                        .foregroundStyle(Color.white)
                    Text("v\(update.version) · \(update.publishedLabel)")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(SettingsStyle.secondary)
                }
                Spacer(minLength: 8)
                if installed != nil {
                    Button("Update preview", systemImage: "arrow.triangle.2.circlepath") {
                        state.perform(.update, for: product.id)
                    }
                    .buttonStyle(MarketplaceGlassButtonStyle(compact: true))
                } else {
                    Button("View", systemImage: "arrow.up.right") {
                        state.selectProduct(product.id, returningTo: .updates)
                    }
                    .buttonStyle(MarketplaceGlassButtonStyle(compact: true))
                }
            }
            Text(update.releaseNote)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.78))
            if let notice = state.notice, notice.appID == product.id, notice.action == .update, installed != nil {
                MarketplaceInlineNotice(message: notice.message)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .settingsCard(radius: 20)
    }
}

private struct MarketplaceParityDiscoverHero: View {
    @Binding var state: MarketplacePreviewState

    private var placement: MarketplaceEditorialPlacement {
        MarketplacePreviewState.editorialPlacements.first ?? MarketplaceEditorialPlacement(
            id: "discover-fallback",
            eyebrow: "Tosh Marketplace",
            title: "Find something useful.",
            body: "Browse control apps for your iPhone remote.",
            productID: MarketplacePreviewState.products.first?.id,
            tone: .teal,
            actionLabel: "Explore"
        )
    }

    private var product: MarketplaceCatalogProduct? {
        placement.productID.flatMap { id in MarketplacePreviewState.products.first { $0.id == id } }
    }

    var body: some View {
        let family = placement.tone.family
        let shape = RoundedRectangle(cornerRadius: SettingsStyle.heroRadius, style: .continuous)
        Button {
            if let productID = placement.productID {
                state.selectProduct(productID, returningTo: .discover)
            }
        } label: {
            HStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(placement.eyebrow.uppercased())
                        .font(.system(size: 11, weight: .heavy))
                        .tracking(0.6)
                        .foregroundStyle(family.color)
                    Text(placement.title)
                        .font(.system(size: 30, weight: .heavy))
                        .foregroundStyle(Color.white)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(placement.body)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(SettingsStyle.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(placement.actionLabel)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 16)
                        .frame(height: 34)
                        .toshGlass(in: Capsule(), tint: family.color.opacity(0.5), fallback: family.color.opacity(0.7))
                }
                Spacer(minLength: 12)
                ToshAppIcon(symbol: product?.symbol ?? "square.grid.2x2", family: product?.family ?? family, size: 112)
            }
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    shape.fill(Color(white: 0.09))
                    shape.fill(RadialGradient(colors: [family.color.opacity(0.38), .clear], center: .topLeading, startRadius: 0, endRadius: 460))
                }
            }
            .overlay(shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
            .clipShape(shape)
            .contentShape(shape)
        }
        .buttonStyle(SettingsPressStyle(scale: 0.99))
        .accessibilityLabel(placement.actionLabel)
    }
}

private struct MarketplaceParityFeaturedRail: View {
    @Binding var state: MarketplacePreviewState

    private var placements: ArraySlice<MarketplaceEditorialPlacement> {
        MarketplacePreviewState.editorialPlacements.dropFirst()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("From the community")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color.white)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("See all", systemImage: "arrow.right") {
                    state.selectTab(.categories)
                }
                .buttonStyle(MarketplaceGlassButtonStyle(compact: true))
            }
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(placements) { placement in
                        card(placement)
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func card(_ placement: MarketplaceEditorialPlacement) -> some View {
        Button {
            if let productID = placement.productID {
                state.selectProduct(productID, returningTo: .discover)
            } else {
                state.selectTab(.categories)
            }
        } label: {
            VStack(alignment: .leading, spacing: 9) {
                Text(placement.eyebrow.uppercased())
                    .font(.system(size: 10.5, weight: .heavy))
                    .tracking(0.5)
                    .foregroundStyle(placement.tone.family.color)
                Text(placement.title)
                    .font(.system(size: 15, weight: .heavy))
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(placement.body)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(SettingsStyle.secondary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                Spacer(minLength: 0)
                Text(placement.actionLabel)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.white)
            }
            .frame(width: 236, height: 150, alignment: .topLeading)
            .padding(16)
            .settingsCard(radius: 20)
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(SettingsPressStyle(scale: 0.98))
        .accessibilityLabel(placement.actionLabel)
    }
}

struct MarketplaceParityCategoriesSurface: View {
    @Binding var state: MarketplacePreviewState

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            MarketplaceCategoryAccordion(state: $state)
            MarketplaceProductSection(
                title: state.selectedCategory == "all" ? "All public products" : categoryTitle(state.selectedCategory),
                products: state.products(for: .categories),
                state: $state,
                returnTab: .categories
            )
        }
    }

    private func categoryTitle(_ category: String) -> String {
        category == "all" ? "All" : category.capitalized
    }
}

private struct MarketplaceCategoryAccordion: View {
    @Binding var state: MarketplacePreviewState
    @FocusState private var focusedCategory: String?
    @Environment(\.toshSurfaceMode) private var mode

    private var categories: [String] { MarketplacePreviewState.categoryOptions }

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width >= 760 {
                HStack(spacing: 10) {
                    ForEach(categories, id: \.self) { category in
                        panel(category)
                            .frame(maxWidth: state.selectedCategory == category ? .infinity : 156)
                    }
                }
            } else {
                VStack(spacing: 9) {
                    ForEach(categories, id: \.self) { category in
                        panel(category)
                            .frame(maxWidth: .infinity, minHeight: state.selectedCategory == category ? 150 : 56, maxHeight: state.selectedCategory == category ? 200 : 64)
                    }
                }
            }
        }
        .frame(minHeight: 320, maxHeight: 400)
        .onMoveCommand { direction in moveFocus(direction) }
        .onAppear { focusedCategory = state.selectedCategory }
    }

    private func panel(_ category: String) -> some View {
        let selected = state.selectedCategory == category
        return Button { select(category) } label: {
            MarketplaceCategoryPanel(category: category, selected: selected)
        }
        .buttonStyle(.plain)
        .focused($focusedCategory, equals: category)
        .onHover { if $0 { select(category) } }
        .accessibilityLabel("Browse \(categoryTitle(category))")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func select(_ category: String) {
        guard state.selectedCategory != category else { return }
        withAnimation(mode.reduceMotion ? nil : .spring(duration: 0.55, bounce: 0.08)) {
            state.selectCategory(category)
            focusedCategory = category
        }
    }

    private func moveFocus(_ direction: MoveCommandDirection) {
        guard let focusedCategory, let index = categories.firstIndex(of: focusedCategory) else { return }
        let step: Int
        switch direction {
        case .left, .up: step = -1
        case .right, .down: step = 1
        @unknown default: step = 1
        }
        let next = categories[(index + step + categories.count) % categories.count]
        select(next)
    }

    private func categoryTitle(_ category: String) -> String {
        category == "all" ? "All" : category.capitalized
    }
}

private struct MarketplaceCategoryPanel: View {
    let category: String
    let selected: Bool

    private var title: String { category == "all" ? "All" : category.capitalized }

    private var symbol: String {
        switch category {
        case "work": "briefcase.fill"
        case "play": "play.fill"
        case "create": "paintbrush.fill"
        case "develop": "hammer.fill"
        default: "square.grid.2x2"
        }
    }

    private var family: ToshIconFamily {
        switch category {
        case "work": .violet
        case "play": .rose
        case "create": .amber
        case "develop": .teal
        default: .graphite
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        ZStack(alignment: .bottomLeading) {
            shape.fill(Color(white: 0.10))
            LinearGradient(
                colors: [family.color.opacity(selected ? 0.60 : 0.24), family.color.opacity(selected ? 0.10 : 0.02)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: symbol)
                .font(.system(size: selected ? 44 : 28, weight: .semibold))
                .foregroundStyle(Color.white.opacity(selected ? 0.92 : 0.62))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            Text(title)
                .font(.system(size: 15, weight: .heavy))
                .foregroundStyle(Color.white)
                .padding(16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(shape)
        .overlay(shape.strokeBorder(selected ? Color.white.opacity(0.75) : Color.white.opacity(0.12), lineWidth: selected ? 2 : 1))
    }
}

struct MarketplaceParityProductDetailView: View {
    let product: MarketplaceCatalogProduct
    let returnTab: MarketplaceTab
    @Binding var state: MarketplacePreviewState
    @State private var selectedTab: MarketplaceProductDetailTab = .overview
    @Namespace private var tabSpace
    @Environment(\.toshSurfaceMode) private var mode

    private var category: String { product.categories.first?.capitalized ?? "All" }
    private var installedApp: MarketplacePreviewApp? { state.app(for: product.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            MarketplaceDetailBackButton(title: "Back to \(returnTab.title)") {
                state.backToTab(returnTab)
            }
            hero
            stats
            detailTabs
            detailContent
        }
        .onAppear { selectedTab = .overview }
        .onChange(of: product.id) { _, _ in selectedTab = .overview }
    }

    private var hero: some View {
        let shape = RoundedRectangle(cornerRadius: SettingsStyle.heroRadius, style: .continuous)
        return HStack(alignment: .center, spacing: 22) {
            ToshAppIcon(symbol: product.symbol, family: product.family, size: 96)
            VStack(alignment: .leading, spacing: 8) {
                Text("FOR \(category.uppercased())")
                    .font(.system(size: 11, weight: .heavy))
                    .tracking(0.6)
                    .foregroundStyle(product.family.color)
                Text(product.name)
                    .font(.system(size: 30, weight: .heavy))
                    .foregroundStyle(Color.white)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(product.summary)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(SettingsStyle.secondary)
                Text("By \(product.publisher)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(SettingsStyle.tertiary)
                MarketplaceStatusChips(
                    product: product,
                    installed: installedApp
                )
                primaryActions
                secondaryActions
                MarketplaceAccessLine(product: product, account: state.account)
            }
            Spacer(minLength: 4)
        }
        .padding(28)
        .frame(maxWidth: .infinity, minHeight: 250, alignment: .leading)
        .background {
            ZStack {
                shape.fill(Color(white: 0.09))
                shape.fill(RadialGradient(colors: [product.family.color.opacity(0.40), .clear], center: .topLeading, startRadius: 0, endRadius: 520))
            }
        }
        .overlay(shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        .clipShape(shape)
    }

    private var primaryActions: some View {
        HStack(spacing: 8) {
            if let installedApp {
                Button("Open", systemImage: "arrow.up.right.square") { state.perform(.open, for: product.id) }
                    .buttonStyle(MarketplaceGlassButtonStyle(prominent: true))
                if installedApp.updateAvailable {
                    Button("Update", systemImage: "arrow.triangle.2.circlepath") { state.perform(.update, for: product.id) }
                        .buttonStyle(MarketplaceGlassButtonStyle())
                }
            } else {
                Button("Install", systemImage: "arrow.down.circle") { state.perform(.install, for: product.id) }
                    .buttonStyle(MarketplaceGlassButtonStyle(prominent: true))
            }
        }
        .padding(.top, 4)
    }

    private var secondaryActions: some View {
        HStack(spacing: 8) {
            Button("Share", systemImage: "square.and.arrow.up") { state.perform(.share, for: product.id) }
                .buttonStyle(MarketplaceGlassButtonStyle(compact: true))
            if installedApp != nil {
                Button("Manage", systemImage: "slider.horizontal.3") { state.perform(.manage, for: product.id) }
                    .buttonStyle(MarketplaceGlassButtonStyle(compact: true))
                Button("App settings", systemImage: "gearshape") { state.showSettings(for: product.id) }
                    .buttonStyle(MarketplaceGlassButtonStyle(compact: true))
                Button("Uninstall", systemImage: "trash") { state.perform(.uninstall, for: product.id) }
                    .buttonStyle(MarketplaceGlassButtonStyle(compact: true))
            }
        }
    }

    private var stats: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 0)], spacing: 0) {
            MarketplaceParityStat(label: "RATINGS", value: product.rating.reviewCount == 0 ? "New" : product.rating.score.formatted(.number.precision(.fractionLength(1))), detail: product.rating.reviewCount == 0 ? "No ratings yet" : "\(product.rating.reviewCount) public ratings")
            MarketplaceParityStat(label: "CATEGORY", value: category, detail: product.categories.joined(separator: " · "))
            MarketplaceParityStat(label: "DEVELOPER", value: product.publisher, detail: "Public publisher")
            MarketplaceParityStat(label: "CONTROLS", value: "\(product.controls.count)", detail: "Added to the remote")
            MarketplaceParityStat(label: "RELEASE", value: "v\(product.latestVersion)", detail: "Public release")
            MarketplaceParityStat(label: "HOSTS", value: "1", detail: "Compatible hosts")
        }
        .padding(.vertical, 6)
        .settingsCard(radius: 20)
    }

    private var detailTabs: some View {
        HStack(spacing: 4) {
            ForEach(MarketplaceProductDetailTab.allCases) { tab in
                let isSelected = selectedTab == tab
                Button {
                    withAnimation(mode.reduceMotion ? nil : SettingsMotion.morph) { selectedTab = tab }
                } label: {
                    Text(tab.title)
                        .font(.system(size: 13, weight: isSelected ? .heavy : .semibold))
                        .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.72))
                        .lineLimit(1)
                        .padding(.horizontal, 14)
                        .frame(height: 34)
                        .background {
                            if isSelected {
                                ToshSelectionHighlight(namespace: tabSpace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(SettingsPressStyle(scale: 0.97))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Capsule().fill(SettingsStyle.sunken))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.06), lineWidth: 1))
        .fixedSize()
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var detailContent: some View {
        VStack(alignment: .leading, spacing: 28) {
            if let notice = state.notice, notice.appID == product.id { MarketplaceInlineNotice(message: notice.message) }
            switch selectedTab {
            case .overview:
                MarketplaceControlShowcase(product: product)
            case .ratings:
                ratingsContent
            case .updates:
                updatesContent
            case .privacy:
                privacyContent
            }
        }
        .padding(.top, 6)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var ratingsContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            MarketplaceParitySectionHeading(title: "Ratings & Reviews", subtitle: "Public reviews")
            MarketplaceRatingLabel(rating: product.rating)
            ForEach(product.reviews) { review in
                VStack(alignment: .leading, spacing: 5) {
                    Text(review.title).font(.system(size: 14, weight: .heavy)).foregroundStyle(Color.white)
                    Text(review.body).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.white.opacity(0.78))
                    Text(review.author).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(SettingsStyle.tertiary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .settingsCard(radius: 18)
            }
        }
    }

    private var updatesContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            MarketplaceParitySectionHeading(title: "What’s New", subtitle: "Release notes")
            ForEach(MarketplacePreviewState.updates.filter { $0.productID == product.id }) { update in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("v\(update.version)").font(.system(size: 14, weight: .heavy).monospacedDigit()).foregroundStyle(Color.white)
                        Spacer()
                        Text(update.publishedLabel).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(SettingsStyle.secondary)
                    }
                    Text(update.releaseNote).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.white.opacity(0.78))
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .settingsCard(radius: 18)
            }
        }
    }

    private var privacyContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            MarketplaceParitySectionHeading(title: "Privacy & Permissions", subtitle: "Public metadata")
            VStack(alignment: .leading, spacing: 12) {
                Label("No private package data is shown in this preview.", systemImage: "lock.shield")
                Label("Host permissions are reviewed by SwitchinTosh before activation.", systemImage: "checkmark.shield")
                Label("Control actions run on your paired Mac, inside the permissions you grant.", systemImage: "macwindow")
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color.white.opacity(0.82))
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .settingsCard(radius: 18)
        }
    }
}

private struct MarketplaceParityStat: View {
    let label: String
    let value: String
    let detail: String

    var body: some View {
        VStack(spacing: 4) {
            Text(label).font(.system(size: 10, weight: .heavy)).tracking(0.5).foregroundStyle(SettingsStyle.tertiary)
            Text(value).font(.system(size: 15, weight: .heavy)).foregroundStyle(Color.white).multilineTextAlignment(.center).lineLimit(2)
            Text(detail).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(SettingsStyle.secondary).multilineTextAlignment(.center).lineLimit(2)
        }
        .frame(maxWidth: .infinity, minHeight: 74)
        .padding(.horizontal, 8)
        .overlay(alignment: .trailing) { Rectangle().fill(Color.white.opacity(0.08)).frame(width: 1).padding(.vertical, 10) }
        .accessibilityElement(children: .combine)
    }
}

private struct MarketplaceParitySectionHeading: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Color.white)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(SettingsStyle.secondary)
        }
    }
}

private struct MarketplaceControlShowcase: View {
    let product: MarketplaceCatalogProduct

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if let about = product.about {
                VStack(alignment: .leading, spacing: 10) {
                    MarketplaceParitySectionHeading(title: "About", subtitle: product.summary)
                    Text(about)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.82))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .settingsCard(radius: 18)
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                MarketplaceParitySectionHeading(title: "What it controls", subtitle: "Actions this app adds to your iPhone remote")
                VStack(spacing: 0) {
                    ForEach(Array(product.controls.enumerated()), id: \.element.id) { index, control in
                        if index > 0 { SettingsDivider() }
                        SettingsRow(title: control.title, detail: control.detail, symbol: control.symbol, family: product.family) {
                            EmptyView()
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .settingsCard(radius: 18)
            }
            if !product.permissions.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    MarketplaceParitySectionHeading(title: "Needs", subtitle: "Mac permissions this app asks for")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 8) {
                        ForEach(product.permissions, id: \.self) { permission in
                            MarketplaceChip(label: permission, symbol: "checkmark.shield", tint: product.family.color)
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                MarketplaceParitySectionHeading(title: "Screenshots", subtitle: "Preview slots")
                MarketplaceScreenshotGallery(slots: product.screenshots, compact: false)
            }
        }
    }
}
