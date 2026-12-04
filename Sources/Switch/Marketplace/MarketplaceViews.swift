import SwiftUI

struct MarketplaceWorkspaceContent: View {
    @Binding var state: MarketplacePreviewState

    private var isProductRoute: Bool {
        if case .product = state.route {
            return true
        }
        return false
    }

    var body: some View {
        ScrollView {
            MarketplaceRouteContent(state: $state)
                .frame(maxWidth: isProductRoute ? 1120 : 860, alignment: .leading)
                .padding(.horizontal, SettingsStyle.margin)
                .padding(.top, 14)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onChange(of: state.notice) { _, notice in
            if let notice {
                AccessibilityNotification.Announcement(notice.message).post()
            }
        }
    }
}

private struct MarketplaceRouteContent: View {
    @Binding var state: MarketplacePreviewState

    var body: some View {
        Group {
            if state.contentState != .ready {
                MarketplaceContentStateSurface(state: $state)
            } else {
                switch state.route {
                case .home(let tab):
                    MarketplaceParityHomeSurface(tab: tab, state: $state)
                case .product(let id, let returnTab):
                    if let product = state.product(for: id) {
                        MarketplaceParityProductDetailView(product: product, returnTab: returnTab, state: $state)
                    } else {
                        MarketplaceContentStateSurface(state: $state, title: "Product unavailable", message: "This local product fixture is unavailable.")
                    }
                case .appSettings(let id, let returnAppID):
                    if let app = state.app(for: id) {
                        MarketplaceAppSettingsView(app: app, returnAppID: returnAppID, state: $state)
                    } else {
                        MarketplaceContentStateSurface(state: $state, title: "Settings unavailable", message: "This local app settings fixture is unavailable.")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

struct MarketplaceProductSection: View {
    let title: String
    let products: [MarketplaceCatalogProduct]
    @Binding var state: MarketplacePreviewState
    let returnTab: MarketplaceTab

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color.white)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text(products.count == 1 ? "1 app" : "\(products.count) apps")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(SettingsStyle.secondary)
            }
            if products.isEmpty {
                MarketplaceNoMatchesSurface(state: $state)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 16)], alignment: .leading, spacing: 16) {
                    ForEach(products) { product in
                        MarketplaceProductCard(product: product, state: $state, returnTab: returnTab)
                    }
                }
            }
        }
    }
}

struct MarketplaceStatusChips: View {
    let product: MarketplaceCatalogProduct
    let installed: MarketplacePreviewApp?
    var packageMissing = false

    var body: some View {
        HStack(spacing: 5) {
            MarketplaceChip(label: product.requiredPlan.accessLabel, tint: product.requiredPlan.tint)
            if packageMissing {
                MarketplaceChip(label: "Package not built yet", symbol: "shippingbox", tint: SettingsStyle.secondary)
            }
            if let installed {
                if installed.updateAvailable {
                    MarketplaceChip(label: "Update · v\(installed.latestVersion)", symbol: "arrow.triangle.2.circlepath", tint: SettingsStyle.attention)
                } else {
                    MarketplaceChip(label: "Installed · v\(installed.installedVersion)", symbol: "checkmark.circle.fill", tint: SettingsStyle.good)
                }
            }
        }
    }
}

struct MarketplaceAccessLine: View {
    let product: MarketplaceCatalogProduct
    let account: MarketplacePreviewAccount

    var body: some View {
        let allowed = account.plan.map { $0 >= product.requiredPlan } ?? false
        Label(product.accessLine(for: account), systemImage: allowed ? "checkmark.seal" : "lock")
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(SettingsStyle.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct MarketplaceProductCard: View {
    let product: MarketplaceCatalogProduct
    @Binding var state: MarketplacePreviewState
    let returnTab: MarketplaceTab

    private var installed: MarketplacePreviewApp? {
        state.app(for: product.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                ToshAppIcon(symbol: product.symbol, family: product.family, size: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text(product.name)
                        .font(.system(size: 15, weight: .heavy))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                    Text(product.publisher)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(SettingsStyle.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            Text(product.summary)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.78))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                MarketplaceRatingLabel(rating: product.rating)
                Spacer(minLength: 0)
            }
            MarketplaceStatusChips(
                product: product,
                installed: installed
            )
            MarketplaceScreenshotGallery(slots: product.screenshots, compact: true)
            HStack(spacing: 8) {
                Button("View", systemImage: "arrow.up.right") {
                    state.selectProduct(product.id, returningTo: returnTab)
                }
                .buttonStyle(MarketplaceGlassButtonStyle())
                if installed != nil {
                    Button("Open", systemImage: "arrow.up.right.square") {
                        state.perform(.open, for: product.id)
                    }
                    .buttonStyle(MarketplaceGlassButtonStyle(prominent: true))
                } else {
                    Button("Install", systemImage: "arrow.down.circle") {
                        state.perform(.install, for: product.id)
                    }
                    .buttonStyle(MarketplaceGlassButtonStyle(prominent: true))
                }
            }
            MarketplaceAccessLine(product: product, account: state.account)
            if let notice = state.notice, notice.appID == product.id {
                MarketplaceInlineNotice(message: notice.message)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .settingsCard(radius: 22)
        .accessibilityElement(children: .contain)
    }
}

struct MarketplaceScreenshotGallery: View {
    let slots: [MarketplaceScreenshotSlot]
    var compact = false

    var body: some View {
        if compact {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(slots) { slot in
                        screenshotSlot(slot)
                            .frame(width: 118)
                    }
                }
            }
            .scrollIndicators(.hidden)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 10)], spacing: 10) {
                ForEach(slots) { slot in
                    screenshotSlot(slot)
                }
            }
        }
    }

    @ViewBuilder
    private func screenshotSlot(_ slot: MarketplaceScreenshotSlot) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Group {
            if let imageName = slot.imageName {
                Image(imageName)
                    .resizable()
                    .scaledToFill()
            } else {
                Color.white.opacity(0.06)
                    .overlay {
                        Image(systemName: "photo")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(SettingsStyle.tertiary)
                    }
            }
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(slot.label), 1920 by 1080 image slot")
    }
}

private struct MarketplaceAppSettingsView: View {
    let app: MarketplacePreviewApp
    let returnAppID: String
    @Binding var state: MarketplacePreviewState

    private var family: ToshIconFamily {
        state.product(for: app.id)?.family ?? .blue
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            MarketplaceDetailBackButton(title: "Back to \(app.name)") {
                state.backToApp(returnAppID)
            }
            MarketplacePageHeader(
                eyebrow: "App settings",
                title: app.name,
                subtitle: "A local manifest-shaped blueprint. The host owns values, persistence, permissions, and execution."
            )
            ForEach(app.settingsBlueprint.sections) { section in
                SettingsGroup(title: section.title) {
                    ForEach(Array(section.items.enumerated()), id: \.element.id) { index, item in
                        if index > 0 {
                            SettingsDivider()
                        }
                        AppSettingItemRow(item: item, family: family) { message in
                            state.notice = MarketplacePreviewNotice(appID: app.id, action: .manage, message: message)
                        }
                    }
                }
            }
            if let notice = state.notice, notice.appID == app.id {
                MarketplaceInlineNotice(message: notice.message)
            }
        }
    }
}

private struct AppSettingItemRow: View {
    let item: AppSettingItem
    let family: ToshIconFamily
    let onPreviewAction: (String) -> Void
    @Environment(\.settingsAccent) private var accent
    @State private var toggleValue: Bool
    @State private var choiceValue: String
    @State private var sliderValue: Double

    init(item: AppSettingItem, family: ToshIconFamily, onPreviewAction: @escaping (String) -> Void) {
        self.item = item
        self.family = family
        self.onPreviewAction = onPreviewAction
        _toggleValue = State(initialValue: item.value.lowercased() == "on" || item.value.lowercased() == "true")
        _choiceValue = State(initialValue: item.value)
        let parsed = Double(item.value) ?? 0
        if case .slider(let minimum, let maximum, _) = item.control, minimum.isFinite, maximum.isFinite, minimum <= maximum {
            _sliderValue = State(initialValue: Swift.min(Swift.max(parsed, minimum), maximum))
        } else {
            _sliderValue = State(initialValue: parsed)
        }
    }

    var body: some View {
        SettingsRow(title: item.title, detail: detail, symbol: item.symbol, family: family) {
            control
        }
    }

    private var detail: String {
        switch item.control {
        case .toggle: toggleValue ? "On" : "Off"
        case .choice: choiceValue
        case .slider: sliderValue.formatted(.number.precision(.fractionLength(1)))
        case .action, .navigation: item.value
        }
    }

    @ViewBuilder
    private var control: some View {
        if !item.control.isValid {
            Text("Unavailable")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(SettingsStyle.secondary)
                .accessibilityLabel("\(item.title) unavailable because its metadata is invalid")
        } else {
            switch item.control {
            case .toggle:
                Toggle(item.title, isOn: $toggleValue)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(accent)
                    .accessibilityLabel(item.title)
                    .accessibilityHint("Preview only")
                    .onChange(of: toggleValue) { _, _ in
                        onPreviewAction(item.previewAction ?? "Toggle is preview-only")
                    }
            case .choice(let options):
                SettingsMenuPicker(options: options, selection: $choiceValue, title: { $0 })
                    .accessibilityLabel(item.title)
                    .accessibilityHint("Preview only")
                    .onChange(of: choiceValue) { _, _ in
                        onPreviewAction(item.previewAction ?? "Choice is preview-only")
                    }
            case .slider(let minimum, let maximum, let step):
                Slider(value: $sliderValue, in: minimum...maximum, step: step)
                    .tint(accent)
                    .frame(width: 170)
                    .accessibilityLabel(item.title)
                    .accessibilityHint("Preview only")
                    .onChange(of: sliderValue) { _, _ in
                        onPreviewAction(item.previewAction ?? "Slider is preview-only")
                    }
            case .action:
                Button("Try Preview") {
                    onPreviewAction(item.previewAction ?? "Action is preview-only")
                }
                .buttonStyle(MarketplaceGlassButtonStyle(compact: true))
                .accessibilityLabel("Try \(item.title) preview action")
            case .navigation(let destination):
                Button("Open") {
                    onPreviewAction("\(destination) stays inside the local preview.")
                }
                .buttonStyle(MarketplaceGlassButtonStyle(compact: true))
                .accessibilityLabel("Open \(destination) preview")
            }
        }
    }
}

private struct MarketplaceContentStateSurface: View {
    @Binding var state: MarketplacePreviewState
    let title: String
    let message: String?

    init(state: Binding<MarketplacePreviewState>, title: String? = nil, message: String? = nil) {
        _state = state
        self.title = title ?? "Marketplace preview"
        self.message = message
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(SettingsStyle.tertiary)
                .accessibilityHidden(true)
            Text(titleForState)
                .font(.system(size: 22, weight: .heavy))
                .foregroundStyle(Color.white)
            Text(message ?? messageForState)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(SettingsStyle.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Retry Preview") {
                state.setContentState(.ready)
            }
            .buttonStyle(MarketplaceGlassButtonStyle())
            .accessibilityLabel("Retry Marketplace preview")
            .opacity(state.contentState == .ready ? 0 : 1)
        }
        .padding(24)
        .frame(maxWidth: 560, alignment: .leading)
        .settingsCard()
    }

    private var titleForState: String {
        if message != nil { return title }
        switch state.contentState {
        case .loading: return "Loading Marketplace preview"
        case .empty: return "No products in this preview"
        case .ready: return title
        case .error: return "Marketplace preview error"
        case .unavailable: return "Marketplace preview unavailable"
        }
    }

    private var messageForState: String {
        switch state.contentState {
        case .loading: "A local loading-style state is shown. No service request is running."
        case .empty: "The local surface is empty. Public navigation and Back remain available."
        case .ready: ""
        case .error(let message), .unavailable(let message): message
        }
    }

    private var icon: String {
        switch state.contentState {
        case .loading: "progress.indicator"
        case .empty: "square.stack.3d.up.slash"
        case .ready: "storefront"
        case .error: "xmark.octagon"
        case .unavailable: "exclamationmark.triangle"
        }
    }
}

private struct MarketplaceNoMatchesSurface: View {
    @Binding var state: MarketplacePreviewState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("No matching products")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Color.white)
            Text("Try another search or reset the category filter. Public catalog data remains local to this preview.")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(SettingsStyle.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Reset Browse Filters") {
                state.setSearchText("")
                state.selectCategory("all")
            }
            .buttonStyle(MarketplaceGlassButtonStyle(compact: true))
        }
        .padding(18)
        .frame(maxWidth: 520, alignment: .leading)
        .settingsCard(radius: 20)
    }
}

struct MarketplacePageHeader: View {
    let eyebrow: String
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(eyebrow.uppercased())
                .font(.system(size: 11, weight: .heavy))
                .tracking(0.6)
                .foregroundStyle(SettingsStyle.tertiary)
            Text(title)
                .font(.system(size: 32, weight: .heavy))
                .foregroundStyle(Color.white)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(SettingsStyle.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct MarketplaceDetailBackButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(title, systemImage: "chevron.left", action: action)
            .buttonStyle(MarketplaceGlassButtonStyle(compact: true))
            .accessibilityLabel(title)
    }
}

struct MarketplaceRatingLabel: View {
    let rating: MarketplaceProductRating

    var body: some View {
        HStack(spacing: 5) {
            Text("★★★★★")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(SettingsStyle.attention)
            Text("\(rating.score.formatted(.number.precision(.fractionLength(1)))) · \(rating.reviewCount)")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(SettingsStyle.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Rated \(rating.score) out of 5 from \(rating.reviewCount) reviews")
    }
}

struct MarketplaceInlineNotice: View {
    let message: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(SettingsStyle.attention)
            Text(message)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.07)))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(message)
        .accessibilityAddTraits(.updatesFrequently)
    }
}
