import Foundation

@MainActor
enum SwitchinToshSettingsBlueprint {
    static let id = "switchintosh.settings"
    static let version = "1.0"

    static func make(
        launchAtLogin: Bool,
        autoUpdateCheck: Bool,
        prefs: SwitchPreferences,
        accessibilityGranted: Bool,
        screenCaptureGranted: Bool
    ) -> AppSettingsBlueprint {
        AppSettingsBlueprint(
            id: id,
            version: version,
            sections: [
                AppSettingsSection(
                    id: "switchintosh.general",
                    title: "General",
                    items: [
                        toggle(
                            id: "switchintosh.general.auto-update",
                            symbol: "arrow.down.circle",
                            title: "Check for updates automatically",
                            value: autoUpdateCheck
                        ),
                        AppSettingItem(
                            id: "switchintosh.general.hotkeys",
                            symbol: "keyboard",
                            title: "Hotkeys",
                            value: "Configured",
                            control: .navigation(destination: "Hotkeys"),
                            previewAction: nil
                        ),
                        AppSettingItem(
                            id: "switchintosh.general.quit",
                            symbol: "power",
                            title: "Quit Switch",
                            value: "Action",
                            control: .action,
                            previewAction: nil
                        )
                    ]
                ),
                AppSettingsSection(
                    id: "switchintosh.picker.behavior",
                    title: "Behavior",
                    items: [
                        toggle(id: "switchintosh.picker.sticky", symbol: "pin", title: "Sticky picker", value: prefs.stickyMode),
                        toggle(id: "switchintosh.picker.keyboard-only", symbol: "keyboard", title: "Keyboard only", value: prefs.disableMouse),
                        toggle(id: "switchintosh.picker.reduce-motion", symbol: "figure.walk", title: "Reduce motion", value: prefs.disableAnimations),
                        toggle(id: "switchintosh.picker.hide-menu-bar-icon", symbol: "menubar.rectangle", title: "Hide menu bar icon", value: prefs.hideMenuBarIcon),
                        toggle(id: "switchintosh.remote.workspace-gesture", symbol: "hand.draw", title: "Workspace swipe gesture", value: prefs.workspaceGesturesEnabled),
                        toggle(id: "switchintosh.remote.installed-app-gesture", symbol: "square.stack.3d.forward.dottedline", title: "Installed-app swipe gesture", value: prefs.installedControlAppGesturesEnabled),
                        toggle(id: "switchintosh.remote.haptics", symbol: "waveform.path", title: "Remote haptics", value: prefs.hapticsEnabled),
                        toggle(id: "switchintosh.picker.type-to-filter", symbol: "line.3.horizontal.decrease", title: "Type to filter", value: prefs.typeToFilter),
                        toggle(id: "switchintosh.picker.static-order", symbol: "list.number", title: "Static order", value: prefs.staticOrder),
                        toggle(id: "switchintosh.picker.hide-minimized", symbol: "macwindow.on.rectangle", title: "Hide minimized and hidden windows", value: prefs.hideMinimizedWindows),
                        toggle(id: "switchintosh.picker.number-key-hints", symbol: "number", title: "Show number key hints", value: prefs.showNumberKeyHints),
                        toggle(id: "switchintosh.picker.windowless-apps", symbol: "square.stack.3d.up", title: "Include apps with no windows", value: prefs.includeWindowlessApps),
                        toggle(id: "switchintosh.picker.thumbnails", symbol: "rectangle.on.rectangle", title: "Show thumbnails", value: prefs.showThumbnails),
                        toggle(id: "switchintosh.picker.thumbnail-stoplights", symbol: "trafficlight", title: "Show stoplights on thumbnails", value: prefs.showStoplights),
                        toggle(id: "switchintosh.picker.hint-strip", symbol: "rectangle.bottomthird.inset.filled", title: "Show hint strip", value: prefs.showHintStrip),
                        toggle(id: "switchintosh.picker.title-first", symbol: "text.alignleft", title: "Show window title first", value: prefs.showTitleFirst)
                    ]
                ),
                AppSettingsSection(
                    id: "switchintosh.picker.vertical",
                    title: "Vertical mode",
                    items: [
                        toggle(id: "switchintosh.picker.vertical-list", symbol: "list.bullet", title: "Vertical list", value: prefs.verticalList),
                        toggle(id: "switchintosh.picker.vertical-header", symbol: "rectangle.topthird.inset.filled", title: "Show top header", value: prefs.verticalShowHeader),
                        toggle(id: "switchintosh.picker.vertical-preview", symbol: "rectangle.inset.filled", title: "Show preview", value: prefs.verticalShowPreview),
                        toggle(id: "switchintosh.picker.vertical-stoplights", symbol: "trafficlight", title: "Show stoplights", value: prefs.verticalShowStoplights)
                    ]
                ),
                AppSettingsSection(
                    id: "switchintosh.picker.sizing",
                    title: "Sizing",
                    items: [
                        slider(id: "switchintosh.picker.columns", symbol: "rectangle.split.3x1", title: "Columns", value: Double(prefs.gridColumns), minimum: 3, maximum: 6, step: 1),
                        slider(id: "switchintosh.picker.thumbnail-size", symbol: "rectangle.inset.filled", title: "Thumbnail size", value: prefs.thumbnailHeight, minimum: 80, maximum: 300, step: 5),
                        slider(id: "switchintosh.picker.icon-size", symbol: "app.dashed", title: "App icon size", value: prefs.appIconSize, minimum: 20, maximum: 48, step: 2),
                        AppSettingItem(
                            id: "switchintosh.picker.reset-sizing",
                            symbol: "arrow.counterclockwise",
                            title: "Reset sizing",
                            value: "Action",
                            control: .action,
                            previewAction: nil
                        )
                    ]
                ),
                AppSettingsSection(
                    id: "switchintosh.picker.advanced",
                    title: "Advanced",
                    items: [
                        slider(id: "switchintosh.picker.activation-delay", symbol: "timer", title: "Picker activation delay", value: prefs.pickerActivationDelay, minimum: 0, maximum: 300, step: 10),
                        toggle(id: "switchintosh.picker.shift-reverse", symbol: "arrow.uturn.backward", title: "Reverse with Shift tap", value: prefs.shiftTapReverses)
                    ]
                ),
                AppSettingsSection(
                    id: "switchintosh.picker.cross-space",
                    title: "Cross-Space",
                    items: [
                        toggle(id: "switchintosh.picker.cross-space-windows", symbol: "square.3.layers.3d", title: "Show cross-Space windows", value: prefs.showCrossSpace),
                        toggle(id: "switchintosh.picker.mix-spaces", symbol: "arrow.triangle.merge", title: "Mix by recent use", value: prefs.mruMixSpaces)
                    ]
                ),
                AppSettingsSection(
                    id: "switchintosh.picker.excluded-apps",
                    title: "Excluded apps",
                    items: [
                        AppSettingItem(
                            id: "switchintosh.picker.excluded-apps.manage",
                            symbol: "xmark.app",
                            title: "Excluded apps",
                            value: prefs.blacklist.isEmpty ? "None" : "\(prefs.blacklist.count)",
                            control: .navigation(destination: "Excluded apps"),
                            previewAction: nil
                        )
                    ]
                ),
                AppSettingsSection(
                    id: "switchintosh.appearance",
                    title: "Appearance",
                    items: [
                        AppSettingItem(
                            id: "switchintosh.appearance.accent",
                            symbol: "paintpalette",
                            title: "Accent",
                            value: prefs.accent.label,
                            control: .choice(options: SwitchPreferences.AccentChoice.allCases.map(\.label)),
                            previewAction: nil
                        ),
                        AppSettingItem(
                            id: "switchintosh.appearance.background",
                            symbol: "rectangle.on.rectangle.angled",
                            title: "Background",
                            value: prefs.backgroundBlur.label,
                            control: .choice(options: SwitchPreferences.BackgroundBlur.allCases.map(\.label)),
                            previewAction: nil
                        )
                    ]
                ),
                AppSettingsSection(
                    id: "switchintosh.host",
                    title: "Host",
                    items: [
                        toggle(id: "switchintosh.host.launch-at-login", symbol: "power", title: "Launch Switch at login", value: launchAtLogin),
                        AppSettingItem(
                            id: "switchintosh.host.connection",
                            symbol: "iphone.and.arrow.forward",
                            title: "Connect iPhone",
                            value: "Pair and manage",
                            control: .navigation(destination: "Connect iPhone"),
                            previewAction: nil
                        ),
                        AppSettingItem(
                            id: "switchintosh.host.accessibility",
                            symbol: "accessibility",
                            title: "Accessibility",
                            value: accessibilityGranted ? "Granted" : "Required",
                            control: .navigation(destination: "Connect iPhone"),
                            previewAction: nil
                        ),
                        AppSettingItem(
                            id: "switchintosh.host.screen-recording",
                            symbol: "rectangle.dashed.badge.record",
                            title: "Screen Recording",
                            value: screenCaptureGranted ? "Granted" : "Required",
                            control: .navigation(destination: "Connect iPhone"),
                            previewAction: nil
                        )
                    ]
                )
            ]
        )
    }

    private static func toggle(id: String, symbol: String, title: String, value: Bool) -> AppSettingItem {
        AppSettingItem(
            id: id,
            symbol: symbol,
            title: title,
            value: value ? "On" : "Off",
            control: .toggle,
            previewAction: nil
        )
    }

    private static func slider(
        id: String,
        symbol: String,
        title: String,
        value: Double,
        minimum: Double,
        maximum: Double,
        step: Double
    ) -> AppSettingItem {
        AppSettingItem(
            id: id,
            symbol: symbol,
            title: title,
            value: String(format: "%.0f", value),
            control: .slider(minimum: minimum, maximum: maximum, step: step),
            previewAction: nil
        )
    }
}
