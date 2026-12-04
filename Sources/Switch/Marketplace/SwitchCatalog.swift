import SwiftUI

struct MarketplaceControl: Hashable, Identifiable {
    let title: String
    let detail: String
    let symbol: String

    var id: String { title }
}

extension MarketplacePreviewState {
    static let appDefinitions: [MarketplacePreviewApp] = [
        MarketplacePreviewApp(
            id: "product.switchintosh-controls",
            name: "SwitchinTosh Controls",
            publisher: "Tosh Company",
            symbol: "rectangle.on.rectangle",
            installedVersion: "1.0.0",
            latestVersion: "1.0.0",
            summary: "Windows, apps, Spaces, and playback from your iPhone.",
            settingsBlueprint: AppSettingsBlueprint(
                id: "switchintosh-controls",
                version: "1.0",
                sections: [
                    AppSettingsSection(
                        id: "controls.gestures",
                        title: "Gestures",
                        items: [
                            AppSettingItem(id: "controls.workspace-swipe", symbol: "hand.draw", title: "Workspace swipe", value: "On", control: .toggle, previewAction: "Toggle preview value"),
                            AppSettingItem(id: "controls.app-swipe", symbol: "square.stack", title: "Control-app swipe", value: "On", control: .toggle, previewAction: "Toggle preview value"),
                            AppSettingItem(id: "controls.haptics", symbol: "waveform", title: "Remote haptics", value: "On", control: .toggle, previewAction: "Toggle preview value"),
                        ]
                    ),
                    AppSettingsSection(
                        id: "controls.switching",
                        title: "Switching",
                        items: [
                            AppSettingItem(id: "controls.order", symbol: "arrow.up.arrow.down", title: "Window order", value: "Recent", control: .choice(options: ["Recent", "Static"]), previewAction: "Choose a local preview order"),
                            AppSettingItem(id: "controls.picker", symbol: "chevron.right", title: "Picker settings", value: "Destination", control: .navigation(destination: "Picker"), previewAction: "Navigation remains local"),
                        ]
                    ),
                ]
            )
        ),
        MarketplacePreviewApp(
            id: "product.launchintosh",
            name: "Launchintosh",
            publisher: "Tosh Company",
            symbol: "square.grid.3x3.fill",
            installedVersion: "0.1.0",
            latestVersion: "0.2.0",
            summary: "Launch apps, saved states, and pinned sites from your iPhone.",
            settingsBlueprint: AppSettingsBlueprint(
                id: "launchintosh",
                version: "1.0",
                sections: [
                    AppSettingsSection(
                        id: "launch.layout",
                        title: "Layout",
                        items: [
                            AppSettingItem(id: "launch.icon-size", symbol: "square.resize", title: "Icon size", value: "Medium", control: .choice(options: ["Small", "Medium", "Large"]), previewAction: "Choose a local preview size"),
                            AppSettingItem(id: "launch.show-names", symbol: "textformat", title: "Show app names", value: "On", control: .toggle, previewAction: "Toggle preview value"),
                            AppSettingItem(id: "launch.per-page", symbol: "square.grid.3x3", title: "Items per page", value: "12", control: .slider(minimum: 6, maximum: 24, step: 2), previewAction: "Adjust a local preview value"),
                        ]
                    ),
                    AppSettingsSection(
                        id: "launch.behavior",
                        title: "Behavior",
                        items: [
                            AppSettingItem(id: "launch.reset", symbol: "arrow.counterclockwise", title: "Reset pages", value: "Preview action", control: .action, previewAction: "Reset is preview-only"),
                            AppSettingItem(id: "launch.sites", symbol: "chevron.right", title: "Pinned websites", value: "Destination", control: .navigation(destination: "Pinned websites"), previewAction: "Navigation remains local"),
                        ]
                    ),
                ]
            )
        ),
        MarketplacePreviewApp(
            id: "product.ai-controller",
            name: "AI Controller",
            publisher: "Tosh Company",
            symbol: "terminal.fill",
            installedVersion: "0.1.0",
            latestVersion: "0.1.0",
            summary: "Start, watch, and approve terminal agent sessions from your iPhone.",
            settingsBlueprint: AppSettingsBlueprint(
                id: "ai-controller",
                version: "1.0",
                sections: [
                    AppSettingsSection(
                        id: "ai.safety",
                        title: "Safety",
                        items: [
                            AppSettingItem(id: "ai.confirm", symbol: "checkmark.shield", title: "Confirm terminal commands", value: "On", control: .toggle, previewAction: "Toggle preview value"),
                            AppSettingItem(id: "ai.scope", symbol: "lock.shield", title: "Approval scope", value: "Destructive only", control: .choice(options: ["Every action", "Destructive only"]), previewAction: "Choose a local preview scope"),
                            AppSettingItem(id: "ai.idle", symbol: "timer", title: "Idle timeout (minutes)", value: "20", control: .slider(minimum: 5, maximum: 60, step: 5), previewAction: "Adjust a local preview value"),
                        ]
                    ),
                    AppSettingsSection(
                        id: "ai.sessions",
                        title: "Sessions",
                        items: [
                            AppSettingItem(id: "ai.stop-all", symbol: "stop.circle", title: "Stop all sessions", value: "Preview action", control: .action, previewAction: "Stop is preview-only"),
                            AppSettingItem(id: "ai.history", symbol: "chevron.right", title: "Thread history", value: "Destination", control: .navigation(destination: "Thread history"), previewAction: "Navigation remains local"),
                        ]
                    ),
                ]
            )
        ),
    ]

    static let products: [MarketplaceCatalogProduct] = [
        MarketplaceCatalogProduct(
            id: "product.switchintosh-controls",
            name: "SwitchinTosh Controls",
            publisher: "Tosh Company",
            symbol: "rectangle.on.rectangle",
            family: .blue,
            summary: "The default remote: windows, apps, Spaces, and playback.",
            latestVersion: "1.0.0",
            categories: ["work", "play"],
            rating: MarketplaceProductRating(score: 0, reviewCount: 0),
            requiredPlan: .free,
            reviews: [],
            compatibleHostSummary: "Built into the SwitchinTosh Mac host.",
            controls: [
                MarketplaceControl(title: "Switch windows", detail: "Jump to any open window or app from the remote.", symbol: "rectangle.on.rectangle"),
                MarketplaceControl(title: "Spaces", detail: "A two-finger swipe moves between Mac Spaces.", symbol: "hand.draw"),
                MarketplaceControl(title: "Player", detail: "Play, pause, and skip media on this Mac.", symbol: "playpause.fill"),
                MarketplaceControl(title: "Connection", detail: "Pairing and live connection status.", symbol: "iphone.radiowaves.left.and.right"),
            ],
            permissions: ["Accessibility", "Screen Recording", "Local Network"],
            screenshots: marketplaceScreenshotSlots(prefix: "switchintosh-controls"),
            about: "Ships with SwitchinTosh and is always installed. Every other control app builds on it."
        ),
        MarketplaceCatalogProduct(
            id: "product.launchintosh",
            name: "Launchintosh",
            publisher: "Tosh Company",
            symbol: "square.grid.3x3.fill",
            family: .orange,
            summary: "Launch apps, saved states, and pinned sites in one tap.",
            latestVersion: "0.2.0",
            categories: ["work"],
            rating: MarketplaceProductRating(score: 0, reviewCount: 0),
            requiredPlan: .free,
            reviews: [],
            compatibleHostSummary: "Works with the SwitchinTosh Mac host.",
            controls: [
                MarketplaceControl(title: "Launch or focus", detail: "Open an app, or bring its window forward if it is already running.", symbol: "arrow.up.forward.app"),
                MarketplaceControl(title: "Saved app states", detail: "Reopen an editor project or browser account exactly as you left it.", symbol: "tray.full"),
                MarketplaceControl(title: "Pinned websites", detail: "Open a site in a browser you choose, with a safe fallback.", symbol: "globe"),
                MarketplaceControl(title: "Custom icons", detail: "Two-letter fallbacks or your own image for every pin.", symbol: "photo"),
            ],
            permissions: ["Accessibility", "Automation"],
            screenshots: marketplaceScreenshotSlots(prefix: "launchintosh"),
            about: "In development. This listing is a preview: installing records nothing until the Launchintosh package is published."
        ),
        MarketplaceCatalogProduct(
            id: "product.ai-controller",
            name: "AI Controller",
            publisher: "Tosh Company",
            symbol: "terminal.fill",
            family: .violet,
            summary: "Start, watch, steer, and approve agent sessions on your Mac.",
            latestVersion: "0.1.0",
            categories: ["develop", "work"],
            rating: MarketplaceProductRating(score: 0, reviewCount: 0),
            requiredPlan: .plus,
            reviews: [],
            compatibleHostSummary: "Works with the SwitchinTosh Mac host.",
            controls: [
                MarketplaceControl(title: "Sessions", detail: "Start, pause, stop, and resume terminal conversations.", symbol: "play.circle"),
                MarketplaceControl(title: "Approvals", detail: "Confirm terminal, file, and destructive actions before they run.", symbol: "checkmark.shield"),
                MarketplaceControl(title: "Threads", detail: "Switch conversations with a three-finger swipe.", symbol: "bubble.left.and.bubble.right"),
                MarketplaceControl(title: "Kill switch", detail: "Stop everything at once if a session goes wrong.", symbol: "stop.circle"),
            ],
            permissions: ["Accessibility", "Terminal access", "Local Network"],
            screenshots: marketplaceScreenshotSlots(prefix: "ai-controller"),
            about: "In development. This listing is a preview: installing records nothing until the AI Controller package is published."
        ),
    ]

    static let editorialPlacements: [MarketplaceEditorialPlacement] = [
        MarketplaceEditorialPlacement(id: "editorial.controls", eyebrow: "Built in", title: "Your Mac, from your pocket.", body: "Windows, Spaces, and playback on your iPhone.", productID: "product.switchintosh-controls", tone: .teal, actionLabel: "Explore SwitchinTosh Controls"),
        MarketplaceEditorialPlacement(id: "editorial.launchintosh", eyebrow: "Coming next", title: "Launch anything in one tap.", body: "Apps, saved project states, and pinned sites.", productID: "product.launchintosh", tone: .violet, actionLabel: "View Launchintosh"),
        MarketplaceEditorialPlacement(id: "editorial.ai", eyebrow: "In development", title: "Steer your terminal agents.", body: "Start, watch, and approve sessions from your phone.", productID: "product.ai-controller", tone: .graphite, actionLabel: "View AI Controller"),
        MarketplaceEditorialPlacement(id: "editorial.categories", eyebrow: "Get started", title: "Find your fit.", body: "Browse by the way you work.", productID: nil, tone: .coral, actionLabel: "Browse categories"),
    ]

    static let updates: [MarketplaceUpdatePresentation] = [
        MarketplaceUpdatePresentation(id: "update.launchintosh.today", productID: "product.launchintosh", version: "0.2.0", releaseNote: "Saved states for editors and browsers.", publishedLabel: "Today"),
        MarketplaceUpdatePresentation(id: "update.controls.week", productID: "product.switchintosh-controls", version: "1.0.0", releaseNote: "Workspace swipes and remote haptics.", publishedLabel: "This week"),
        MarketplaceUpdatePresentation(id: "update.ai.week", productID: "product.ai-controller", version: "0.1.0", releaseNote: "Approval prompts for terminal actions.", publishedLabel: "This week"),
    ]
}
