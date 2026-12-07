import Foundation

enum SettingsSidebarRow: Hashable {
    case page(SettingsPage)
    case marketplace
    case marketplaceTab(MarketplaceTab)
}

enum SettingsSidebarStep {
    case previous
    case next
}

struct SettingsNavigation: Equatable {
    static let groups: [[SettingsPage]] = [
        [.general, .picker, .windows, .shortcuts, .appearance],
        [.iphone, .permissions],
        [.about],
    ]

    var page: SettingsPage
    var marketplace: MarketplacePreviewState

    init(page: SettingsPage = .general, marketplace: MarketplacePreviewState = MarketplacePreviewState()) {
        self.page = page
        self.marketplace = marketplace
    }

    var isMarketplaceExpanded: Bool {
        page == .marketplace
    }

    var selectedRow: SettingsSidebarRow {
        isMarketplaceExpanded ? .marketplaceTab(marketplace.selectedSidebarTab) : .page(page)
    }

    func navigationRows() -> [SettingsSidebarRow] {
        var rows = Self.groups.flatMap { $0.map(SettingsSidebarRow.page) }
        if isMarketplaceExpanded {
            rows += MarketplaceTab.allCases.map(SettingsSidebarRow.marketplaceTab)
        } else {
            rows.append(.marketplace)
        }
        return rows
    }

    mutating func select(_ row: SettingsSidebarRow) {
        switch row {
        case .page(.marketplace), .marketplace:
            if page == .marketplace {
                marketplace.selectTab(.discover)
            } else {
                page = .marketplace
            }
        case .page(let page):
            self.page = page
        case .marketplaceTab(let tab):
            page = .marketplace
            marketplace.selectTab(tab)
        }
    }

    mutating func move(_ step: SettingsSidebarStep) {
        let rows = navigationRows()
        let current = rows.firstIndex(of: selectedRow) ?? 0
        let target = min(max(current + (step == .next ? 1 : -1), 0), rows.count - 1)
        guard target != current else { return }
        select(rows[target])
    }
}
