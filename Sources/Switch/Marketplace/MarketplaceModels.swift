import SwiftUI

enum MarketplacePlan: Int, CaseIterable, Comparable, Hashable {
    case free
    case plus
    case premium

    static func < (lhs: MarketplacePlan, rhs: MarketplacePlan) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var label: String {
        switch self {
        case .free: "Tosh Free"
        case .plus: "Tosh+"
        case .premium: "Tosh++"
        }
    }

    var accessLabel: String {
        switch self {
        case .free: "Free"
        case .plus: "Tosh+"
        case .premium: "Tosh++"
        }
    }
}

struct MarketplaceLibraryEntry: Hashable {
    let productID: String
    let installedVersion: String
}

enum MarketplacePreviewAccount: String, CaseIterable, Equatable, Identifiable {
    case signedOut = "none"
    case ava = "test.ava"
    case max = "test.max"
    case nova = "test.nova"

    static let testAccounts: [MarketplacePreviewAccount] = [.ava, .max, .nova]
    static let chooserNote = "Test accounts — local preview, no real sign-in."

    var id: String { rawValue }

    var isSignedIn: Bool {
        self != .signedOut
    }

    var title: String {
        switch self {
        case .signedOut: "Signed out"
        case .ava: "Ava Test"
        case .max: "Max Test"
        case .nova: "Nova Test"
        }
    }

    var email: String? {
        switch self {
        case .signedOut: nil
        case .ava: "ava@tosh.test"
        case .max: "max@tosh.test"
        case .nova: "nova@tosh.test"
        }
    }

    var initials: String? {
        switch self {
        case .signedOut: nil
        case .ava: "AT"
        case .max: "MT"
        case .nova: "NT"
        }
    }

    var plan: MarketplacePlan? {
        switch self {
        case .signedOut: nil
        case .ava: .free
        case .max: .plus
        case .nova: .premium
        }
    }

    var planLabel: String {
        plan?.label ?? "Public browsing"
    }

    var developerPublisher: String? {
        self == .nova ? "Nova Test Studio" : nil
    }

    var family: ToshIconFamily {
        switch self {
        case .signedOut: .graphite
        case .ava: .rose
        case .max: .blue
        case .nova: .violet
        }
    }

    var library: [MarketplaceLibraryEntry] {
        let controls = MarketplaceLibraryEntry(productID: "product.switchintosh-controls", installedVersion: "1.0.0")
        switch self {
        case .signedOut, .ava:
            return [controls]
        case .max:
            return [controls, MarketplaceLibraryEntry(productID: "product.launchintosh", installedVersion: "0.1.0")]
        case .nova:
            return [
                controls,
                MarketplaceLibraryEntry(productID: "product.launchintosh", installedVersion: "0.2.0"),
                MarketplaceLibraryEntry(productID: "product.ai-controller", installedVersion: "0.1.0"),
            ]
        }
    }

    var updateCount: Int {
        MarketplacePreviewState.installedApps(for: self).filter(\.updateAvailable).count
    }

    var libraryLabel: String {
        let count = library.count
        return count == 1 ? "1 app" : "\(count) apps"
    }

    var accessibilityLabel: String {
        guard isSignedIn else { return "Signed out, public browsing" }
        var parts = [title, planLabel]
        if developerPublisher != nil { parts.append("Developer") }
        parts.append(libraryLabel)
        return parts.joined(separator: ", ")
    }
}

enum MarketplaceInstallOutcome: Equatable {
    case needsSignIn
    case planRequired(required: MarketplacePlan, current: MarketplacePlan)
    case allowed

    var message: String {
        switch self {
        case .needsSignIn:
            "Sign in to install. Nothing was installed."
        case .planRequired(let required, let current):
            "Install preview — requires \(required.label) (your plan: \(current.label)). Nothing was installed."
        case .allowed:
            "Install preview — nothing was installed."
        }
    }
}

enum MarketplaceTab: String, CaseIterable, Hashable, Identifiable {
    case discover
    case work
    case play
    case create
    case develop
    case categories
    case updates

    var id: String { rawValue }

    var title: String {
        switch self {
        case .discover: "Discover"
        case .work: "Work"
        case .play: "Play"
        case .create: "Create"
        case .develop: "Develop"
        case .categories: "Categories"
        case .updates: "Updates"
        }
    }

    var symbol: String {
        switch self {
        case .discover: "sparkles"
        case .work: "briefcase"
        case .play: "play.fill"
        case .create: "paintbrush"
        case .develop: "hammer"
        case .categories: "square.grid.2x2"
        case .updates: "arrow.triangle.2.circlepath"
        }
    }

    var family: ToshIconFamily {
        switch self {
        case .discover: .blue
        case .work: .violet
        case .play: .rose
        case .create: .amber
        case .develop: .teal
        case .categories: .graphite
        case .updates: .green
        }
    }
}

enum MarketplaceDestination: Hashable {
    case home(tab: MarketplaceTab)
    case product(id: String, returnTab: MarketplaceTab)
    case appSettings(id: String, returnAppID: String)
}

enum MarketplacePreviewAction: Equatable {
    case install
    case open
    case manage
    case uninstall
    case update
    case share
}

struct MarketplacePreviewNotice: Equatable {
    let appID: String
    let action: MarketplacePreviewAction
    let message: String
}

enum MarketplacePreviewMotion: Equatable {
    case instant
    case restrained

    static func style(reducedMotion: Bool) -> MarketplacePreviewMotion {
        reducedMotion ? .instant : .restrained
    }
}

enum MarketplacePreviewContentState: Equatable {
    case loading
    case empty
    case ready
    case error(message: String)
    case unavailable(message: String)
}

struct MarketplaceProductRating: Hashable {
    let score: Double
    let reviewCount: Int
}

struct MarketplaceReview: Hashable, Identifiable {
    let id: String
    let title: String
    let body: String
    let author: String
}
struct MarketplaceScreenshotSlot: Hashable, Identifiable {
    let id: String
    let label: String
    let imageName: String?
}

enum MarketplaceEditorialTone: String, Hashable {
    case violet
    case teal
    case coral
    case graphite

    var family: ToshIconFamily {
        switch self {
        case .violet: .indigo
        case .teal: .teal
        case .coral: .orange
        case .graphite: .graphite
        }
    }
}

struct MarketplaceEditorialPlacement: Hashable, Identifiable {
    let id: String
    let eyebrow: String
    let title: String
    let body: String
    let productID: String?
    let tone: MarketplaceEditorialTone
    let actionLabel: String
}

struct MarketplaceUpdatePresentation: Hashable, Identifiable {
    let id: String
    let productID: String
    let version: String
    let releaseNote: String
    let publishedLabel: String
}

struct MarketplaceCatalogProduct: Hashable, Identifiable {
    let id: String
    let name: String
    let publisher: String
    let symbol: String
    let family: ToshIconFamily
    let summary: String
    let latestVersion: String
    let categories: [String]
    let rating: MarketplaceProductRating
    let requiredPlan: MarketplacePlan
    let reviews: [MarketplaceReview]
    let compatibleHostSummary: String
    let controls: [MarketplaceControl]
    let permissions: [String]
    let screenshots: [MarketplaceScreenshotSlot]
    var about: String? = nil
    var tags: [String] = []

    func installOutcome(for account: MarketplacePreviewAccount) -> MarketplaceInstallOutcome {
        guard let plan = account.plan else { return .needsSignIn }
        return plan >= requiredPlan ? .allowed : .planRequired(required: requiredPlan, current: plan)
    }

    func accessLine(for account: MarketplacePreviewAccount) -> String {
        guard let plan = account.plan else {
            switch requiredPlan {
            case .free: return "Free app · sign in to install"
            case .plus: return "Needs Tosh+ · sign in to install"
            case .premium: return "Premium · needs Tosh++ · sign in to install"
            }
        }
        if plan >= requiredPlan {
            return "Included with your plan · \(plan.label)"
        }
        return "Requires \(requiredPlan.label) · your plan: \(plan.label)"
    }
}

struct MarketplacePreviewApp: Identifiable, Hashable {
    let id: String
    let name: String
    let publisher: String
    let symbol: String
    let installedVersion: String
    let latestVersion: String
    let summary: String
    let settingsBlueprint: AppSettingsBlueprint

    var updateAvailable: Bool {
        installedVersion != latestVersion
    }

    func installed(at version: String) -> MarketplacePreviewApp {
        MarketplacePreviewApp(
            id: id,
            name: name,
            publisher: publisher,
            symbol: symbol,
            installedVersion: version,
            latestVersion: latestVersion,
            summary: summary,
            settingsBlueprint: settingsBlueprint
        )
    }
}

extension AppSettingControlKind {
    var isValid: Bool {
        switch self {
        case .toggle, .action, .navigation:
            true
        case .choice(let options):
            !options.isEmpty
        case .slider(let minimum, let maximum, let step):
            minimum.isFinite && maximum.isFinite && step.isFinite && minimum <= maximum && step > 0
        }
    }
}

func marketplaceScreenshotSlots(prefix: String) -> [MarketplaceScreenshotSlot] {
    (1...4).map { index in
        MarketplaceScreenshotSlot(
            id: "\(prefix).screenshot-\(index)",
            label: "Screenshot \(index)",
            imageName: nil
        )
    }
}

struct MarketplacePreviewState: Equatable {
    static let categoryOptions = ["all", "work", "play", "create", "develop"]

    var account: MarketplacePreviewAccount = .signedOut
    var contentState: MarketplacePreviewContentState = .ready
    var route: MarketplaceDestination = .home(tab: .discover)
    var searchText = ""
    var selectedCategory = "all"
    var notice: MarketplacePreviewNotice?
    var isAccountChooserPresented = false

    static func installedApps(for account: MarketplacePreviewAccount) -> [MarketplacePreviewApp] {
        account.library.compactMap { entry in
            appDefinitions.first { $0.id == entry.productID }?.installed(at: entry.installedVersion)
        }
    }

    var visibleApps: [MarketplacePreviewApp] {
        contentState == .ready ? Self.installedApps(for: account) : []
    }

    var updateBadgeCount: Int {
        account.updateCount
    }

    var availableUpdates: [MarketplacePreviewApp] {
        visibleApps.filter(\.updateAvailable)
    }

    var selectedSidebarTab: MarketplaceTab {
        switch route {
        case .home(let tab), .product(_, let tab):
            tab
        case .appSettings(let id, _):
            tabForProduct(id) ?? .discover
        }
    }

    func app(for id: String) -> MarketplacePreviewApp? {
        visibleApps.first(where: { $0.id == id })
    }

    func product(for id: String) -> MarketplaceCatalogProduct? {
        Self.products.first { $0.id == id }
    }

    func releaseNote(for app: MarketplacePreviewApp) -> String? {
        Self.updates.first { $0.productID == app.id && $0.version == app.latestVersion }?.releaseNote
    }

    func products(for tab: MarketplaceTab) -> [MarketplaceCatalogProduct] {
        let tabProducts: [MarketplaceCatalogProduct]
        switch tab {
        case .discover, .categories:
            tabProducts = Self.products
        case .work, .play, .create, .develop:
            tabProducts = Self.products.filter { $0.categories.contains(tab.rawValue) }
        case .updates:
            let updatedIDs = Set(Self.updates.map(\.productID))
            tabProducts = Self.products.filter { updatedIDs.contains($0.id) }
        }

        let categoryProducts: [MarketplaceCatalogProduct]
        if tab == .categories && selectedCategory != "all" {
            categoryProducts = tabProducts.filter { $0.categories.contains(selectedCategory) }
        } else {
            categoryProducts = tabProducts
        }

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return categoryProducts }
        return categoryProducts.filter { product in
            [product.name, product.publisher, product.summary, product.categories.joined(separator: " ")]
                .joined(separator: " ")
                .lowercased()
                .contains(query)
        }
    }

    mutating func selectAccount(_ newAccount: MarketplacePreviewAccount) {
        let tab = selectedSidebarTab
        account = newAccount
        contentState = .ready
        notice = nil
        isAccountChooserPresented = false
        if case .appSettings(let id, _) = route, app(for: id) == nil {
            route = .home(tab: tab)
        }
    }

    mutating func setContentState(_ contentState: MarketplacePreviewContentState) {
        let tab = selectedSidebarTab
        self.contentState = contentState
        route = .home(tab: tab)
        notice = nil
    }

    mutating func selectTab(_ tab: MarketplaceTab) {
        route = .home(tab: tab)
        notice = nil
    }

    mutating func selectProduct(_ id: String, returningTo tab: MarketplaceTab) {
        guard product(for: id) != nil else {
            notice = nil
            return
        }
        route = .product(id: id, returnTab: tab)
        notice = nil
    }

    mutating func showSettings(for id: String) {
        guard app(for: id) != nil else {
            notice = nil
            return
        }
        route = .appSettings(id: id, returnAppID: id)
        notice = nil
    }

    mutating func backToTab(_ tab: MarketplaceTab) {
        route = .home(tab: tab)
        notice = nil
    }

    mutating func backToApp(_ id: String) {
        guard app(for: id) != nil else {
            notice = nil
            return
        }
        route = .product(id: id, returnTab: tabForProduct(id) ?? .discover)
        notice = nil
    }

    @discardableResult
    mutating func goBack() -> Bool {
        switch route {
        case .home:
            return false
        case .product(_, let returnTab):
            backToTab(returnTab)
        case .appSettings(let id, _):
            if app(for: id) != nil {
                backToApp(id)
            } else {
                route = .home(tab: selectedSidebarTab)
                notice = nil
            }
        }
        return true
    }

    mutating func setSearchText(_ text: String) {
        searchText = text
        notice = nil
    }

    mutating func selectCategory(_ category: String) {
        guard Self.categoryOptions.contains(category) else {
            notice = nil
            return
        }
        selectedCategory = category
        route = .home(tab: .categories)
        notice = nil
    }

    @MainActor
    mutating func perform(_ action: MarketplacePreviewAction, for id: String) {
        guard let product = product(for: id) else {
            notice = nil
            return
        }

        if ![.install, .open, .share].contains(action), app(for: id) == nil {
            notice = nil
            return
        }

        let message: String
        switch action {
        case .install:
            let outcome = product.installOutcome(for: account)
            message = outcome.message
            if outcome == .needsSignIn {
                isAccountChooserPresented = true
            }
        case .open:
            message = "Public detail preview only — no app was launched."
        case .manage:
            message = "Manage preview only — the host app owns these settings."
        case .uninstall:
            message = "Uninstall preview only — no app was removed."
        case .update:
            message = "Update preview only — no package was downloaded or installed."
        case .share:
            message = "Share preview only — no link was copied."
        }
        notice = MarketplacePreviewNotice(appID: id, action: action, message: message)
    }

    private func tabForProduct(_ id: String) -> MarketplaceTab? {
        product(for: id) == nil ? nil : .categories
    }
}
