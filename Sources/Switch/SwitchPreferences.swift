import AppKit
import SwiftUI
import Combine
import SwitchinToshCore

extension UserDefaults {
    func read<T>(_ key: String, default fallback: T) -> T {
        (object(forKey: key) as? T) ?? fallback
    }
}

@MainActor
final class SwitchPreferences: ObservableObject {
    static let shared = SwitchPreferences()
    nonisolated static let defaultThumbnailHeight = 130.0
    nonisolated static let defaultAppIconSize = 32.0
    nonisolated static let defaultGridColumns = 4
    nonisolated static let defaultMaxListRows = 8
    nonisolated static let defaultMaxGridRows = 3
    nonisolated static let defaultPanelWidthScale = 1.0
    nonisolated static let minPanelWidthScale = 0.65  // 572pt grid, above its 560pt floor
    nonisolated static let maxPanelWidthScale = 2.4  // covers the 300pt thumbnail maximum when migrating
    nonisolated static let defaultGridPanelWidth = 880.0
    nonisolated static let defaultListPanelWidth = 520.0
    nonisolated static let minListPanelWidth = 460.0  // the default hint strip keeps its padding
    nonisolated static let defaultPickerActivationDelay = 80.0
    nonisolated static let compactThumbnailHeight = 72.0

    // For the event tap and panel sizing, which read defaults directly instead of this main-actor state.
    nonisolated static var storedShowThumbnails: Bool { UserDefaults.standard.read(showThumbnailsKey, default: true) }
    nonisolated static var storedVerticalShowPreview: Bool { UserDefaults.standard.read(verticalShowPreviewKey, default: true) }
    nonisolated static var storedActivationDelay: Double { UserDefaults.standard.read(pickerActivationDelayKey, default: defaultPickerActivationDelay) }

    /// Home row beats Vim, and either one turns off type to filter.
    nonisolated static func storedInputModes() -> (homeRow: Bool, vim: Bool, typeToFilter: Bool) {
        let defaults = UserDefaults.standard
        let homeRow = defaults.bool(forKey: homeRowSelectionKey)
        let vim = !homeRow && defaults.bool(forKey: vimNavigationKey)
        return (homeRow, vim, !(vim || homeRow) && defaults.read(typeToFilterKey, default: true))
    }

    enum AccentChoice: String, CaseIterable, Identifiable {
        case system, rose, blue, mint, peach, lavender, monochrome
        case crimson, orange, amber, green, cyan, cobalt, violet, magenta
        var id: String { rawValue }
        static let soft: [AccentChoice] = [.system, .rose, .blue, .mint, .peach, .lavender, .monochrome]
        static let vivid: [AccentChoice] = [.crimson, .orange, .amber, .green, .cyan, .cobalt, .violet, .magenta]
        var label: String { self == .monochrome ? "Mono" : rawValue.capitalized }
        var color: Color {
            switch self {
            case .system: return Color.accentColor
            case .rose: return Color(red: 0.741, green: 0.514, blue: 0.467)
            case .blue: return Color(red: 0.40, green: 0.62, blue: 0.92)
            case .mint: return Color(red: 0.42, green: 0.80, blue: 0.69)
            case .peach: return Color(red: 0.98, green: 0.69, blue: 0.49)
            case .lavender: return Color(red: 0.66, green: 0.58, blue: 0.86)
            case .monochrome:
                // Light grey vanishes on light material; dark grey there.
                return Color(nsColor: NSColor(name: nil) {
                    NSColor(white: $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? 0.86 : 0.25, alpha: 1)
                })
            case .crimson: return Color(red: 0.91, green: 0.13, blue: 0.22)
            case .orange: return Color(red: 1.00, green: 0.44, blue: 0.00)
            case .amber: return Color(red: 1.00, green: 0.72, blue: 0.00)
            case .green: return Color(red: 0.10, green: 0.74, blue: 0.28)
            case .cyan: return Color(red: 0.00, green: 0.68, blue: 0.90)
            case .cobalt: return Color(red: 0.13, green: 0.36, blue: 1.00)
            case .violet: return Color(red: 0.56, green: 0.24, blue: 0.96)
            case .magenta: return Color(red: 0.93, green: 0.13, blue: 0.62)
            }
        }
    }

    enum Appearance: String, CaseIterable, Identifiable {
        case system, light, dark
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
        var nsAppearance: NSAppearance? {
            switch self {
            case .system: return nil
            case .light: return NSAppearance(named: .aqua)
            case .dark: return NSAppearance(named: .darkAqua)
            }
        }
    }

    enum PickerDisplay: String, CaseIterable, Identifiable {
        case mouse, active, primary
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
    }

    enum BackgroundBlur: String, CaseIterable, Identifiable {
        case light, medium, heavy
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
        /// The dark-glass recipe for the picker panel: how much black settles at the bottom and how far up it fades.
        var look: GlassLook {
            switch self {
            case .light: GlassLook(hold: 0, featherEnd: 1.0, strength: 0.55, tint: 0.12)
            case .medium: GlassLook(hold: SwitchTheme.BlackGlass.windowHold, featherEnd: SwitchTheme.BlackGlass.windowFeatherEnd, strength: SwitchTheme.BlackGlass.windowStrength, tint: 0.16)
            case .heavy: GlassLook(hold: 0.10, featherEnd: 0.85, strength: 0.92, tint: 0.26)
            }
        }
    }

    @Published var accent: AccentChoice {
        didSet { UserDefaults.standard.set(accent.rawValue, forKey: accentKey) }
    }

    @Published var backgroundBlur: BackgroundBlur {
        didSet { UserDefaults.standard.set(backgroundBlur.rawValue, forKey: backgroundBlurKey) }
    }

    @Published var appearance: Appearance {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: appearanceKey) }
    }

    @Published var moveCursorToWindow: Bool {
        didSet { UserDefaults.standard.set(moveCursorToWindow, forKey: SwitchPreferences.moveCursorToWindowKey) }
    }

    @Published var showTitleFirst: Bool {
        didSet { UserDefaults.standard.set(showTitleFirst, forKey: showTitleFirstKey) }
    }

    @Published var showCrossSpace: Bool {
        didSet {
            UserDefaults.standard.set(showCrossSpace, forKey: SwitchPreferences.crossSpaceKey)
            persistDefaultControlSettings()
        }
    }

    @Published var stickyMode: Bool {
        didSet { UserDefaults.standard.set(stickyMode, forKey: SwitchPreferences.stickyModeKey) }
    }

    @Published var disableMouse: Bool {
        didSet { UserDefaults.standard.set(disableMouse, forKey: SwitchPreferences.disableMouseKey) }
    }

    @Published var clickOnly: Bool {
        didSet { UserDefaults.standard.set(clickOnly, forKey: SwitchPreferences.clickOnlyKey) }
    }

    @Published var disableAnimations: Bool {
        didSet {
            UserDefaults.standard.set(disableAnimations, forKey: disableAnimationsKey)
            persistDefaultControlSettings()
        }
    }

    @Published var workspaceGesturesEnabled: Bool {
        didSet {
            UserDefaults.standard.set(workspaceGesturesEnabled, forKey: workspaceGesturesKey)
            persistDefaultControlSettings()
        }
    }

    @Published var installedControlAppGesturesEnabled: Bool {
        didSet {
            UserDefaults.standard.set(installedControlAppGesturesEnabled, forKey: installedControlAppGesturesKey)
            persistDefaultControlSettings()
        }
    }

    @Published var hapticsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(hapticsEnabled, forKey: hapticsEnabledKey)
            persistDefaultControlSettings()
        }
    }

    @Published var verticalList: Bool {
        didSet { UserDefaults.standard.set(verticalList, forKey: SwitchPreferences.verticalListKey) }
    }

    @Published var blacklist: Set<String> {
        didSet { UserDefaults.standard.set(Array(blacklist), forKey: SwitchPreferences.blacklistKey) }
    }

    @Published var passthroughApps: Set<String> {
        didSet { UserDefaults.standard.set(Array(passthroughApps), forKey: SwitchPreferences.passthroughAppsKey) }
    }

    @Published var titleExclusions: [String] {
        didSet { UserDefaults.standard.set(titleExclusions, forKey: SwitchPreferences.titleExclusionsKey) }
    }

    /// App-name substrings whose windows are listed even though the app isn't a regular Dock app (#196).
    @Published var includedAppNames: [String] {
        didSet { UserDefaults.standard.set(includedAppNames, forKey: SwitchPreferences.includedAppNamesKey) }
    }

    nonisolated static func isIncluded(_ appName: String, in names: [String]) -> Bool {
        let name = appName.lowercased()
        return names.contains { name.contains($0.lowercased()) }
    }

    @Published var mruMixSpaces: Bool {
        didSet { UserDefaults.standard.set(mruMixSpaces, forKey: mruMixSpacesKey) }
    }

    @Published var staticOrder: Bool {
        didSet {
            UserDefaults.standard.set(staticOrder, forKey: SwitchPreferences.staticOrderKey)
            persistDefaultControlSettings()
        }
    }

    @Published var appOrder: [String] {
        didSet { UserDefaults.standard.set(appOrder, forKey: SwitchPreferences.appOrderKey) }
    }

    @Published var includeWindowlessApps: Bool {
        didSet {
            UserDefaults.standard.set(includeWindowlessApps, forKey: SwitchPreferences.includeWindowlessKey)
            persistDefaultControlSettings()
        }
    }

    @Published var hideMenuBarIcon: Bool {
        didSet { UserDefaults.standard.set(hideMenuBarIcon, forKey: SwitchPreferences.hideMenuBarIconKey) }
    }

    @Published var showThumbnails: Bool {
        didSet {
            UserDefaults.standard.set(showThumbnails, forKey: SwitchPreferences.showThumbnailsKey)
            persistDefaultControlSettings()
        }
    }

    @Published var showStoplights: Bool {
        didSet { UserDefaults.standard.set(showStoplights, forKey: SwitchPreferences.showStoplightsKey) }
    }

    @Published var showQuitButton: Bool {
        didSet { UserDefaults.standard.set(showQuitButton, forKey: SwitchPreferences.showQuitButtonKey) }
    }

    @Published var verticalShowStoplights: Bool {
        didSet { UserDefaults.standard.set(verticalShowStoplights, forKey: SwitchPreferences.verticalShowStoplightsKey) }
    }

    @Published var verticalShowPreview: Bool {
        didSet { UserDefaults.standard.set(verticalShowPreview, forKey: SwitchPreferences.verticalShowPreviewKey) }
    }

    @Published var showDockBadges: Bool {
        didSet { UserDefaults.standard.set(showDockBadges, forKey: SwitchPreferences.showDockBadgesKey) }
    }

    @Published var captureResolution: CaptureResolution {
        didSet { UserDefaults.standard.set(captureResolution.rawValue, forKey: SwitchPreferences.captureResolutionKey) }
    }

    @Published var pickerStyle: PickerStyle {
        didSet { UserDefaults.standard.set(pickerStyle.rawValue, forKey: SwitchPreferences.pickerStyleKey) }
    }

    @Published var layoutStyle: LayoutStyle {
        didSet { UserDefaults.standard.set(layoutStyle.rawValue, forKey: SwitchPreferences.layoutStyleKey) }
    }

    @Published var launcherBundleIDs: [String] {
        didSet { UserDefaults.standard.set(launcherBundleIDs, forKey: SwitchPreferences.launcherBundleIDsKey) }
    }

    @Published var livePreviewEnabled: Bool {
        didSet { UserDefaults.standard.set(livePreviewEnabled, forKey: SwitchPreferences.livePreviewEnabledKey) }
    }

    @Published var tabLevelEnabled: Bool {
        didSet { UserDefaults.standard.set(tabLevelEnabled, forKey: SwitchPreferences.tabLevelEnabledKey) }
    }

    @Published var widgetMode: Bool {
        didSet { UserDefaults.standard.set(widgetMode, forKey: SwitchPreferences.widgetModeKey) }
    }

    @Published var widgetFrameString: String {
        didSet { UserDefaults.standard.set(widgetFrameString, forKey: SwitchPreferences.widgetFrameKey) }
    }

    @Published var baseCornerRadius: Double {
        didSet { UserDefaults.standard.set(baseCornerRadius, forKey: SwitchPreferences.baseCornerRadiusKey) }
    }

    @Published var widgetCorner: WidgetCorner {
        didSet { UserDefaults.standard.set(widgetCorner.rawValue, forKey: SwitchPreferences.widgetCornerKey) }
    }

    @Published var widgetIdleOpacity: Double {
        didSet { UserDefaults.standard.set(widgetIdleOpacity, forKey: SwitchPreferences.widgetIdleOpacityKey) }
    }

    @Published var glassBase: GlassBase {
        didSet { UserDefaults.standard.set(glassBase.rawValue, forKey: SwitchPreferences.glassBaseKey) }
    }

    @Published var glassCards: Bool {
        didSet { UserDefaults.standard.set(glassCards, forKey: SwitchPreferences.glassCardsKey) }
    }

    @Published var cardGlass: CardGlass {
        didSet { UserDefaults.standard.set(cardGlass.rawValue, forKey: SwitchPreferences.cardGlassKey) }
    }

    @Published var cardGlassTint: Double {
        didSet { UserDefaults.standard.set(cardGlassTint, forKey: SwitchPreferences.cardGlassTintKey) }
    }

    @Published var cardCornerRadius: Double {
        didSet { UserDefaults.standard.set(cardCornerRadius, forKey: SwitchPreferences.cardCornerRadiusKey) }
    }

    @Published var groupByWorkspace: Bool {
        didSet { UserDefaults.standard.set(groupByWorkspace, forKey: SwitchPreferences.groupByWorkspaceKey) }
    }

    @Published var recentWindowCount: Int {
        didSet { UserDefaults.standard.set(recentWindowCount, forKey: SwitchPreferences.recentWindowCountKey) }
    }

    @Published var tabWidgetShortcut: Bool {
        didSet { UserDefaults.standard.set(tabWidgetShortcut, forKey: SwitchPreferences.tabWidgetShortcutKey) }
    }

    @Published var pinnedTabs: PinnedTabs {
        didSet { UserDefaults.standard.set(pinnedTabs.rawValue, forKey: SwitchPreferences.pinnedTabsKey) }
    }

    @Published var rememberProjects: Bool {
        didSet { UserDefaults.standard.set(rememberProjects, forKey: SwitchPreferences.rememberProjectsKey) }
    }

    @Published var scrollSpeed: Double {
        didSet { UserDefaults.standard.set(scrollSpeed, forKey: SwitchPreferences.scrollSpeedKey) }
    }

    @Published var titlePills: Bool {
        didSet { UserDefaults.standard.set(titlePills, forKey: SwitchPreferences.titlePillsKey) }
    }

    @Published var lowPowerLite: Bool {
        didSet { UserDefaults.standard.set(lowPowerLite, forKey: SwitchPreferences.lowPowerLiteKey) }
    }

    private(set) var lowPowerActive = ProcessInfo.processInfo.isLowPowerModeEnabled
    private var powerToken: NSObjectProtocol?

    var lite: Bool { lowPowerLite && lowPowerActive }
    var effectiveGlassBase: GlassBase { lite && glassBase == .clear ? .frosted : glassBase }
    var effectiveDisableAnimations: Bool { disableAnimations || lite }
    var effectiveCaptureResolution: CaptureResolution { lite ? .low : captureResolution }

    func watchPowerState() {
        guard powerToken == nil else { return }
        powerToken = NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.lowPowerActive = ProcessInfo.processInfo.isLowPowerModeEnabled
                self.objectWillChange.send()
            }
        }
    }

    @Published var currentDisplayOnly: Bool {
        didSet { UserDefaults.standard.set(currentDisplayOnly, forKey: SwitchPreferences.currentDisplayOnlyKey) }
    }

    @Published var typeToFilter: Bool {
        didSet {
            UserDefaults.standard.set(typeToFilter, forKey: SwitchPreferences.typeToFilterKey)
            if typeToFilter && vimNavigation { vimNavigation = false }
            if typeToFilter && homeRowSelection { homeRowSelection = false }
        }
    }

    @Published var vimNavigation: Bool {
        didSet {
            UserDefaults.standard.set(vimNavigation, forKey: SwitchPreferences.vimNavigationKey)
            if vimNavigation && typeToFilter { typeToFilter = false }
            if vimNavigation && homeRowSelection { homeRowSelection = false }
        }
    }

    @Published var homeRowSelection: Bool {
        didSet {
            UserDefaults.standard.set(homeRowSelection, forKey: SwitchPreferences.homeRowSelectionKey)
            if homeRowSelection && typeToFilter { typeToFilter = false }
            if homeRowSelection && vimNavigation { vimNavigation = false }
        }
    }

    @Published var thumbnailHeight: Double {
        didSet { UserDefaults.standard.set(thumbnailHeight, forKey: SwitchPreferences.thumbnailHeightKey) }
    }

    @Published var appIconSize: Double {
        didSet { UserDefaults.standard.set(appIconSize, forKey: SwitchPreferences.appIconSizeKey) }
    }

    @Published var gridColumns: Int {
        didSet { UserDefaults.standard.set(gridColumns, forKey: SwitchPreferences.gridColumnsKey) }
    }

    @Published var maxListRows: Int {
        didSet { UserDefaults.standard.set(maxListRows, forKey: SwitchPreferences.maxListRowsKey) }
    }

    @Published var maxGridRows: Int {
        didSet { UserDefaults.standard.set(maxGridRows, forKey: SwitchPreferences.maxGridRowsKey) }
    }

    @Published var panelWidthScale: Double {
        didSet { UserDefaults.standard.set(panelWidthScale, forKey: SwitchPreferences.panelWidthScaleKey) }
    }

    @Published var pinnedBundleIDs: Set<String> {
        didSet { UserDefaults.standard.set(Array(pinnedBundleIDs), forKey: SwitchPreferences.pinnedBundleIDsKey) }
    }

    @Published var pickerActivationDelay: Double {
        didSet { UserDefaults.standard.set(pickerActivationDelay, forKey: SwitchPreferences.pickerActivationDelayKey) }
    }

    @Published var shiftTapReverses: Bool {
        didSet { UserDefaults.standard.set(shiftTapReverses, forKey: SwitchPreferences.shiftTapReversesKey) }
    }

    @Published var backtickReverses: Bool {
        didSet { UserDefaults.standard.set(backtickReverses, forKey: SwitchPreferences.backtickReversesKey) }
    }

    @Published var hideMinimizedWindows: Bool {
        didSet {
            UserDefaults.standard.set(hideMinimizedWindows, forKey: SwitchPreferences.hideMinimizedWindowsKey)
            persistDefaultControlSettings()
        }
    }

    private let f01Settings: SettingsStoreBridge

    @Published var pickerDisplay: PickerDisplay {
        didSet { UserDefaults.standard.set(pickerDisplay.rawValue, forKey: SwitchPreferences.pickerDisplayKey) }
    }

    private let accentKey = "switch.accent"
    private let backgroundBlurKey = "switch.backgroundBlur"
    private let appearanceKey = "switch.appearance"
    nonisolated static let moveCursorToWindowKey = "switch.moveCursorToWindow"
    private let showTitleFirstKey = "switch.showTitleFirst"
    nonisolated static let crossSpaceKey = "switch.showCrossSpace"
    private let workspaceGesturesKey = "switch.workspaceGesturesEnabled"
    private let installedControlAppGesturesKey = "switch.installedControlAppGesturesEnabled"
    private let hapticsEnabledKey = "switch.hapticsEnabled"
    nonisolated static let stickyModeKey = "switch.stickyMode"
    nonisolated static let disableMouseKey = "switch.disableMouse"
    nonisolated static let clickOnlyKey = "switch.clickOnly"
    private let disableAnimationsKey = "switch.disableAnimations"
    nonisolated static let verticalListKey = "switch.verticalList"
    nonisolated static let blacklistKey = "switch.blacklist"
    nonisolated static let passthroughAppsKey = "switch.passthroughApps"
    nonisolated static let titleExclusionsKey = "switch.titleExclusions"
    nonisolated static let includedAppNamesKey = "switch.includedAppNames"
    private let mruMixSpacesKey = "switch.mruMixSpaces"
    nonisolated static let staticOrderKey = "switch.staticOrder"
    nonisolated static let appOrderKey = "switch.appOrder"
    nonisolated static let includeWindowlessKey = "switch.includeWindowlessApps"
    nonisolated static let hideMenuBarIconKey = "switch.hideMenuBarIcon"
    nonisolated static let showThumbnailsKey = "switch.showThumbnails"
    nonisolated static let showStoplightsKey = "switch.showStoplights"
    nonisolated static let showQuitButtonKey = "switch.showQuitAppButton"
    nonisolated static let verticalShowStoplightsKey = "switch.verticalShowStoplights"
    nonisolated static let verticalShowPreviewKey = "switch.verticalShowPreview"
    nonisolated static let showDockBadgesKey = "switch.showDockBadges"
    nonisolated static let captureResolutionKey = "switch.captureResolution"
    nonisolated static let pickerStyleKey = "switch.pickerStyle"
    nonisolated static let layoutStyleKey = "switch.layoutStyle"
    nonisolated static let launcherBundleIDsKey = "switch.launcherBundleIDs"
    nonisolated static let livePreviewEnabledKey = "switch.livePreviewEnabled"
    nonisolated static let tabLevelEnabledKey = "switch.tabLevelEnabled"
    nonisolated static let widgetModeKey = "switch.widgetMode"
    nonisolated static let widgetFrameKey = "switch.widgetFrame"
    nonisolated static let baseCornerRadiusKey = "switch.baseCornerRadius"
    nonisolated static let widgetCornerKey = "switch.widgetCorner"
    nonisolated static let widgetIdleOpacityKey = "switch.widgetIdleOpacity"
    nonisolated static let glassBaseKey = "switch.glassBase"
    nonisolated static let glassCardsKey = "switch.glassCards"
    nonisolated static let cardGlassKey = "switch.cardGlass"
    nonisolated static let cardGlassTintKey = "switch.cardGlassTint"
    nonisolated static let cardCornerRadiusKey = "switch.cardCornerRadius"
    nonisolated static let groupByWorkspaceKey = "switch.groupByWorkspace"
    nonisolated static let recentWindowCountKey = "switch.recentWindowCount"
    nonisolated static let tabWidgetShortcutKey = "switch.tabWidgetShortcut"
    nonisolated static let pinnedTabsKey = "switch.pinnedTabs"
    nonisolated static let rememberProjectsKey = "switch.rememberProjects"
    nonisolated static let scrollSpeedKey = "switch.scrollSpeed"
    nonisolated static let titlePillsKey = "switch.titlePills"
    nonisolated static let lowPowerLiteKey = "switch.lowPowerLite"
    nonisolated static let currentDisplayOnlyKey = "switch.currentDisplayOnly"
    nonisolated static let typeToFilterKey = "switch.typeToFilter"
    nonisolated static let vimNavigationKey = "switch.vimNavigation"
    nonisolated static let homeRowSelectionKey = "switch.homeRowSelection"
    // Pick windows 1-9 by layout character; H is left out so ⌘H still hides (#171).
    nonisolated static let homeRowKeys: [Character] = ["a", "s", "d", "f", "g", "j", "k", "l", ";"]
    nonisolated static let thumbnailHeightKey = "switch.thumbnailHeight"
    nonisolated static let appIconSizeKey = "switch.appIconSize"
    nonisolated static let gridColumnsKey = "switch.gridColumns"
    nonisolated static let maxListRowsKey = "switch.maxListRows"
    nonisolated static let maxGridRowsKey = "switch.maxGridRows"
    nonisolated static let panelWidthScaleKey = "switch.panelWidthScale"
    nonisolated static let pinnedBundleIDsKey = "switch.pinnedBundleIDs"
    nonisolated static let pickerActivationDelayKey = "switch.pickerActivationDelay"
    nonisolated static let shiftTapReversesKey = "switch.shiftTapReverses"
    nonisolated static let backtickReversesKey = "switch.backtickReverses"
    nonisolated static let hideMinimizedWindowsKey = "switch.hideMinimizedWindows"
    nonisolated static let pickerDisplayKey = "switch.pickerDisplay"

    private func currentDefaultControlSettings() -> DefaultControlSettings {
        (try? DefaultControlSettings(
            workspaceGesturesEnabled: workspaceGesturesEnabled,
            installedControlAppGesturesEnabled: installedControlAppGesturesEnabled,
            hapticsEnabled: hapticsEnabled,
            showThumbnails: showThumbnails,
            ordering: staticOrder ? .staticOrder : .mostRecentlyUsed,
            visibility: DefaultControlVisibility(
                showCrossWorkspace: showCrossSpace,
                includeWindowlessApps: includeWindowlessApps,
                hideMinimizedWindows: hideMinimizedWindows
            ),
            reducedMotion: disableAnimations
        )) ?? .defaults
    }

    private func persistDefaultControlSettings() {
        try? f01Settings.writeDefaultControlSettings(currentDefaultControlSettings())
    }

    private init() {
        f01Settings = SettingsStoreBridge()
        let persisted = f01Settings.storedDefaultControlSettings()

        accent = AccentChoice(rawValue: UserDefaults.standard.string(forKey: accentKey) ?? "") ?? .system
        appearance = Appearance(rawValue: UserDefaults.standard.string(forKey: appearanceKey) ?? "") ?? .system
        moveCursorToWindow = UserDefaults.standard.bool(forKey: SwitchPreferences.moveCursorToWindowKey)
        backgroundBlur = BackgroundBlur(rawValue: UserDefaults.standard.string(forKey: backgroundBlurKey) ?? "") ?? .light
        showTitleFirst = UserDefaults.standard.bool(forKey: showTitleFirstKey)
        showCrossSpace = (UserDefaults.standard.object(forKey: SwitchPreferences.crossSpaceKey) as? Bool) ?? persisted?.visibility.showCrossWorkspace ?? true
        stickyMode = UserDefaults.standard.bool(forKey: SwitchPreferences.stickyModeKey)
        disableMouse = UserDefaults.standard.bool(forKey: SwitchPreferences.disableMouseKey)
        clickOnly = (UserDefaults.standard.object(forKey: SwitchPreferences.clickOnlyKey) as? Bool) ?? true
        disableAnimations = (UserDefaults.standard.object(forKey: disableAnimationsKey) as? Bool) ?? persisted?.reducedMotion ?? false
        workspaceGesturesEnabled = (UserDefaults.standard.object(forKey: workspaceGesturesKey) as? Bool) ?? persisted?.workspaceGesturesEnabled ?? true
        installedControlAppGesturesEnabled = (UserDefaults.standard.object(forKey: installedControlAppGesturesKey) as? Bool) ?? persisted?.installedControlAppGesturesEnabled ?? true
        hapticsEnabled = (UserDefaults.standard.object(forKey: hapticsEnabledKey) as? Bool) ?? persisted?.hapticsEnabled ?? true
        verticalList = UserDefaults.standard.bool(forKey: SwitchPreferences.verticalListKey)
        blacklist = Set(UserDefaults.standard.stringArray(forKey: SwitchPreferences.blacklistKey) ?? [])
        passthroughApps = Set(UserDefaults.standard.stringArray(forKey: SwitchPreferences.passthroughAppsKey) ?? [])
        titleExclusions = UserDefaults.standard.stringArray(forKey: SwitchPreferences.titleExclusionsKey) ?? []
        includedAppNames = UserDefaults.standard.stringArray(forKey: SwitchPreferences.includedAppNamesKey) ?? []
        mruMixSpaces = (UserDefaults.standard.object(forKey: mruMixSpacesKey) as? Bool) ?? true
        staticOrder = (UserDefaults.standard.object(forKey: SwitchPreferences.staticOrderKey) as? Bool)
            ?? (persisted?.ordering == .staticOrder)
        appOrder = UserDefaults.standard.stringArray(forKey: SwitchPreferences.appOrderKey) ?? []
        includeWindowlessApps = (UserDefaults.standard.object(forKey: SwitchPreferences.includeWindowlessKey) as? Bool) ?? persisted?.visibility.includeWindowlessApps ?? false
        hideMenuBarIcon = UserDefaults.standard.bool(forKey: SwitchPreferences.hideMenuBarIconKey)
        showThumbnails = UserDefaults.standard.object(forKey: SwitchPreferences.showThumbnailsKey) == nil
            ? (persisted?.showThumbnails ?? Self.storedShowThumbnails)
            : Self.storedShowThumbnails
        showStoplights = (UserDefaults.standard.object(forKey: SwitchPreferences.showStoplightsKey) as? Bool) ?? true
        showQuitButton = UserDefaults.standard.bool(forKey: SwitchPreferences.showQuitButtonKey)
        verticalShowStoplights = (UserDefaults.standard.object(forKey: SwitchPreferences.verticalShowStoplightsKey) as? Bool) ?? true
        verticalShowPreview = Self.storedVerticalShowPreview
        showDockBadges = UserDefaults.standard.read(SwitchPreferences.showDockBadgesKey, default: true)
        captureResolution = CaptureResolution(rawValue: UserDefaults.standard.string(forKey: SwitchPreferences.captureResolutionKey) ?? "") ?? .standard
        pickerStyle = PickerStyle(rawValue: UserDefaults.standard.string(forKey: SwitchPreferences.pickerStyleKey) ?? "") ?? .capture
        layoutStyle = LayoutStyle(rawValue: UserDefaults.standard.string(forKey: SwitchPreferences.layoutStyleKey) ?? "") ?? .bento
        launcherBundleIDs = UserDefaults.standard.stringArray(forKey: SwitchPreferences.launcherBundleIDsKey) ?? []
        livePreviewEnabled = UserDefaults.standard.read(SwitchPreferences.livePreviewEnabledKey, default: true)
        tabLevelEnabled = UserDefaults.standard.read(SwitchPreferences.tabLevelEnabledKey, default: true)
        widgetMode = UserDefaults.standard.bool(forKey: SwitchPreferences.widgetModeKey)
        widgetFrameString = UserDefaults.standard.string(forKey: SwitchPreferences.widgetFrameKey) ?? ""
        baseCornerRadius = (UserDefaults.standard.object(forKey: SwitchPreferences.baseCornerRadiusKey) as? Double) ?? 34
        widgetCorner = WidgetCorner(rawValue: UserDefaults.standard.string(forKey: SwitchPreferences.widgetCornerKey) ?? "") ?? .bottomRight
        widgetIdleOpacity = (UserDefaults.standard.object(forKey: SwitchPreferences.widgetIdleOpacityKey) as? Double) ?? 0.55
        glassBase = GlassBase(rawValue: UserDefaults.standard.string(forKey: SwitchPreferences.glassBaseKey) ?? "") ?? .clear
        glassCards = UserDefaults.standard.read(SwitchPreferences.glassCardsKey, default: true)
        cardGlass = CardGlass(rawValue: UserDefaults.standard.string(forKey: SwitchPreferences.cardGlassKey) ?? "") ?? .clear
        cardGlassTint = (UserDefaults.standard.object(forKey: SwitchPreferences.cardGlassTintKey) as? Double) ?? 0.06
        cardCornerRadius = (UserDefaults.standard.object(forKey: SwitchPreferences.cardCornerRadiusKey) as? Double) ?? 24
        groupByWorkspace = UserDefaults.standard.read(SwitchPreferences.groupByWorkspaceKey, default: true)
        recentWindowCount = min(max(UserDefaults.standard.read(SwitchPreferences.recentWindowCountKey, default: 6), 2), 12)
        tabWidgetShortcut = UserDefaults.standard.read(SwitchPreferences.tabWidgetShortcutKey, default: true)
        pinnedTabs = PinnedTabs(rawValue: UserDefaults.standard.string(forKey: SwitchPreferences.pinnedTabsKey) ?? "") ?? .last
        rememberProjects = UserDefaults.standard.read(SwitchPreferences.rememberProjectsKey, default: true)
        scrollSpeed = min(max(UserDefaults.standard.read(SwitchPreferences.scrollSpeedKey, default: 1.8), 1), 4)
        titlePills = UserDefaults.standard.read(SwitchPreferences.titlePillsKey, default: true)
        lowPowerLite = UserDefaults.standard.read(SwitchPreferences.lowPowerLiteKey, default: true)
        currentDisplayOnly = UserDefaults.standard.read(SwitchPreferences.currentDisplayOnlyKey, default: true)
        let inputModes = Self.storedInputModes()
        homeRowSelection = inputModes.homeRow
        vimNavigation = inputModes.vim
        typeToFilter = inputModes.typeToFilter
        thumbnailHeight = (UserDefaults.standard.object(forKey: SwitchPreferences.thumbnailHeightKey) as? Double) ?? Self.defaultThumbnailHeight
        appIconSize = (UserDefaults.standard.object(forKey: SwitchPreferences.appIconSizeKey) as? Double) ?? Self.defaultAppIconSize
        gridColumns = (UserDefaults.standard.object(forKey: SwitchPreferences.gridColumnsKey) as? Int) ?? Self.defaultGridColumns
        maxListRows = (UserDefaults.standard.object(forKey: SwitchPreferences.maxListRowsKey) as? Int) ?? Self.defaultMaxListRows
        maxGridRows = (UserDefaults.standard.object(forKey: SwitchPreferences.maxGridRowsKey) as? Int) ?? Self.defaultMaxGridRows
        // Before this setting, thumbnail size also set the panel width; start from that so nobody's panel shrinks.
        let storedPanelWidth = UserDefaults.standard.object(forKey: SwitchPreferences.panelWidthScaleKey) as? Double
        let panelWidth = Self.clampedPanelWidthScale(storedPanelWidth ?? (UserDefaults.standard.object(forKey: SwitchPreferences.thumbnailHeightKey) as? Double ?? Self.defaultThumbnailHeight) / Self.defaultThumbnailHeight)
        panelWidthScale = panelWidth
        if storedPanelWidth == nil { UserDefaults.standard.set(panelWidth, forKey: SwitchPreferences.panelWidthScaleKey) }
        pinnedBundleIDs = Set(UserDefaults.standard.stringArray(forKey: SwitchPreferences.pinnedBundleIDsKey) ?? [])
        pickerActivationDelay = Self.storedActivationDelay
        shiftTapReverses = UserDefaults.standard.bool(forKey: SwitchPreferences.shiftTapReversesKey)
        backtickReverses = UserDefaults.standard.bool(forKey: SwitchPreferences.backtickReversesKey)
        hideMinimizedWindows = (UserDefaults.standard.object(forKey: SwitchPreferences.hideMinimizedWindowsKey) as? Bool) ?? persisted?.visibility.hideMinimizedWindows ?? false
        pickerDisplay = PickerDisplay(rawValue: UserDefaults.standard.string(forKey: SwitchPreferences.pickerDisplayKey) ?? "") ?? .mouse

        if persisted == nil {
            persistDefaultControlSettings()
        }
    }

    nonisolated static func clampedPanelWidthScale(_ raw: Double?) -> Double {
        min(maxPanelWidthScale, max(minPanelWidthScale, raw ?? defaultPanelWidthScale))
    }
}
