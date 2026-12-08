import AppKit
import SwiftUI

/// Rows now share one glass card per group, so the old per-row backing is a no-op.
struct SettingsRowBackground: View {
    var body: some View { Color.clear }
}

struct SettingsView: View {
    let page: SettingsPage
    let hostService: ControlHostService?
    @StateObject private var model = SettingsModel()
    @ObservedObject private var prefs = SwitchPreferences.shared
    @State private var rejectMessage: String?
    @State private var draggedApp: String?
    @State private var openWindows: [WindowInfo] = []

    init(page: SettingsPage = .general, hostService: ControlHostService? = nil) {
        self.page = page
        self.hostService = hostService
    }

    var body: some View {
        switch page {
        case .general:
            layout { generalSections }
        case .picker:
            layout { pickerSections }
                .onAppear(perform: loadOpenWindows)
        case .windows:
            layout { SavedWindowsSettingsView() }
        case .shortcuts:
            layout { shortcutsSections }
        case .appearance:
            layout { appearanceSections }
        case .iphone:
            layout { connectionSection }
        case .permissions:
            layout { PermissionsSettingsContent() }
        case .about:
            layout { AboutSettingsContent() }
        case .marketplace:
            EmptyView()
        }
    }

    private func layout<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        SettingsPageLayout(title: page.title, subtitle: page.subtitle) { content() }
    }

    // MARK: - Pages

    @ViewBuilder
    private var connectionSection: some View {
        if let hostService {
            F01ConnectionSettingsView(
                service: hostService,
                launchAtLogin: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                )
            )
        } else {
            SettingsEmptyState(
                symbol: "iphone.slash",
                title: "Host service unavailable",
                detail: "The Mac host isn't running. Quit and reopen SwitchinTosh."
            )
        }
    }

    @ViewBuilder
    private var generalSections: some View {
        section("Startup") {
            toggleRow("Launch SwitchinTosh at login",
                              "Run automatically when you sign in to your Mac.",
                              Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                }

        section("SwitchinTosh") {
            VStack(spacing: 0) {
                toggleRow("Hide menu bar icon",
                          "Open Settings with ⌘, in the picker, or by opening SwitchinTosh again.",
                          $prefs.hideMenuBarIcon)
                SettingsDivider(inset: SettingsStyle.rowInset)
                row(title: "Quit SwitchinTosh",
                    detail: "Relaunch any time from Spotlight or your Applications folder.") {
                    Button("Quit") { NSApp.terminate(nil) }
                        .buttonStyle(SettingsPillButtonStyle(destructive: true, height: 28))
                }
            }
        }
    }

    @ViewBuilder
    private var shortcutsSections: some View {

                section("Hotkeys") {
                    VStack(alignment: .leading, spacing: 12) {
                        hotkeyRow("All windows", rows: [("Primary", .allWindows), ("Alternate", .allWindowsAlternate)])
                        hotkeyRow("Current app", rows: [("Primary", .currentApp), ("Alternate", .currentAppAlternate)])
                        hotkeyRow("Spaces", rows: [("Primary", .spaces), ("Alternate", .spacesAlternate)],
                                  detail: "Cycle Spaces. Conflicts with browser tab switching if set to ⌃Tab.")
                        hotkeyRow("Sticky picker", rows: [("All windows", .allWindowsSticky), ("Current app", .currentAppSticky)],
                                  detail: "Opens the picker in sticky mode, leaving your main hotkeys quick.")
                        hotkeyRow("Current Space", rows: [("Primary", .currentSpace)],
                                  detail: "All windows on the current Space only, whatever the cross-Space setting.")
                        hotkeyRow("Current display", rows: [("Primary", .currentDisplay)],
                                  detail: "All windows on the picker's display only, whatever the display setting.")
                        hotkeyRow("Sticky toggle", rows: [("Primary", .stickyToggle)],
                                  detail: "Turns sticky mode on or off for the main hotkeys.")
                        if let msg = rejectMessage {
                            Text(msg)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.red)
                        }
                        HStack {
                            Text("Sticky: ⌘W/Q/H · Hold: ⇧⌘W/Q/H · ⇧ reverse")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Reset") {
                                rejectMessage = nil
                                model.resetHotkeys()
                            }
                            .buttonStyle(SettingsPillButtonStyle(height: 26))
                        }
                        .padding(.top, 4)
                    }
                    .padding(14)
                }
    }

    @ViewBuilder
    private var pickerModeSections: some View {
        section("Mode") {
            SettingsPickerStyleCards(prefs: prefs)
                .padding(14)
        }

        section("Layout") {
            SettingsLayoutStyleCards(prefs: prefs)
                .padding(14)
        }
        .opacity(prefs.pickerStyle == .headless ? 0.45 : 1)
        .allowsHitTesting(prefs.pickerStyle != .headless)

        section("Capture quality") {
            SettingsResolutionPicker(prefs: prefs)
                .padding(14)
        }
        .opacity(prefs.pickerStyle == .headless ? 0.45 : 1)
        .allowsHitTesting(prefs.pickerStyle != .headless)

        section("Launcher") {
            LauncherSettingsView(prefs: prefs)
        }

        section("Floating widget") {
            VStack(spacing: 0) {
                toggleRow("Floating widget",
                          "Docks the picker as a small always-on-top widget you can drag, resize, and click. In a sticky picker press Tab to dock or undock. ⌘Tab focuses the widget so the arrow keys work.",
                          $prefs.widgetMode)
                SettingsDivider(inset: SettingsStyle.rowInset)
                SettingsWidgetCornerPicker(prefs: prefs)
                SettingsDivider(inset: SettingsStyle.rowInset)
                SettingsSliderRow(
                    title: "Idle opacity",
                    symbol: "circle.lefthalf.filled",
                    family: .violet,
                    value: $prefs.widgetIdleOpacity,
                    range: 0.2...1,
                    step: 0.05,
                    valueText: "\(Int((prefs.widgetIdleOpacity * 100).rounded()))%"
                )
            }
        }

        section("Tabs and preview") {
            VStack(spacing: 0) {
                toggleRow("Shift switches tabs",
                          "Tap Shift in the picker to move between the tabs or websites of the selected app.",
                          $prefs.tabLevelEnabled)
                SettingsDivider(inset: SettingsStyle.rowInset)
                toggleRow("⌘⇧Tab opens tabs",
                          "Hold ⌘ and press Shift-Tab to see every tab of the current app as big cards, grouped by workspace. Turn this off to make ⌘⇧Tab start from the oldest window instead.",
                          $prefs.tabWidgetShortcut)
                SettingsDivider(inset: SettingsStyle.rowInset)
                row(title: "Pinned tabs", detail: prefs.pinnedTabs.detail) {
                    SettingsPillPicker(
                        options: PinnedTabs.allCases,
                        selection: $prefs.pinnedTabs,
                        title: { $0.label }
                    )
                }
                SettingsDivider(inset: SettingsStyle.rowInset)
                toggleRow("Live preview",
                          "Hover a window or press Space to watch it in real time beside the picker. Esc closes it.",
                          $prefs.livePreviewEnabled)
                    .inert(prefs.pickerStyle == .headless || !prefs.showThumbnails)
            }
        }
    }

    @ViewBuilder
    private var pickerSections: some View {
                pickerModeSections

                section("Behavior") {
                    VStack(spacing: 0) {
                        toggleRow("Sticky picker",
                                  "Release ⌘ to leave the picker open. Return to switch, Esc to cancel.",
                                  $prefs.stickyMode)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        toggleRow("Keyboard only",
                                  "Ignore mouse hover and click while the picker is open.",
                                  $prefs.disableMouse)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        toggleRow("Click only",
                                  "Ignore mouse hover while the picker is open. Click a window to pick it.",
                                  $prefs.clickOnly)
                            .inert(prefs.disableMouse)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        toggleRow("Vim navigation",
                                  "Use H J K L to move the selection; ⇧⌘H hides. Turns off type to filter and home row keys.",
                                  $prefs.vimNavigation)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        toggleRow("Home row keys",
                                  "Pick the first nine windows with A S D F G J K L ; as well as 1-9. Turns off type to filter and Vim navigation.",
                                  $prefs.homeRowSelection)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        toggleRow("Type to filter",
                                  prefs.vimNavigation || prefs.homeRowSelection
                                    ? "Turn this on to filter windows by typing. Turns off Vim navigation and home row keys."
                                    : "Filter windows by typing while the picker is open. When disabled, ⌘W/⌘Q/⌘H work directly.",
                                  $prefs.typeToFilter)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        toggleRow("Static order",
                                  "Keep windows in the same spot every time instead of sorting by recent use.",
                                  $prefs.staticOrder)
                        if prefs.staticOrder {
                            SettingsDivider(inset: SettingsStyle.rowInset)
                            appOrderList
                        }
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        toggleRow("Only windows on the picker's display",
                                  "List windows on the display the picker opens on (see Show picker on), not every display.",
                                  $prefs.currentDisplayOnly)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        toggleRow("Move the cursor to the window",
                                  "Jump the pointer to the chosen window when it sits on another display.",
                                  $prefs.moveCursorToWindow)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        toggleRow("Hide minimized and hidden windows",
                                  "Leave out windows that are minimized to the Dock or belong to hidden apps.",
                                  $prefs.hideMinimizedWindows)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        toggleRow("Include apps with no windows",
                                  "Show running Dock apps that don't currently have any windows. Picking one activates the app.",
                                  $prefs.includeWindowlessApps)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        toggleRow("Group by workspace",
                                  "Your most recent windows come first, then the rest are grouped under a small title for each workspace, with windows of the same app side by side.",
                                  $prefs.groupByWorkspace)
                            .inert(prefs.staticOrder)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        intSliderRow("Recent windows", "How many of your most recently used windows sit at the top before the workspaces start. \(prefs.recentWindowCount)",
                                     value: $prefs.recentWindowCount, in: 2...12)
                            .inert(!prefs.groupByWorkspace || prefs.staticOrder)
                    }
                }

                advancedSection

                crossSpaceSection

                appListSection(
                    "Pinned apps",
                    caption: "These apps' windows stay at the top of the picker.",
                    emptyText: "Pin an app from the picker.",
                    apps: $prefs.pinnedBundleIDs
                )

                appListSection(
                    "Excluded apps",
                    caption: "Windows from these apps won't appear in the picker.",
                    emptyText: "Nothing excluded.",
                    apps: $prefs.blacklist
                )

                appListSection(
                    "Pass-through apps",
                    caption: "Switch's hotkeys go to these apps while they're frontmost, e.g. a virtual machine or remote desktop.",
                    emptyText: "No pass-through apps.",
                    apps: $prefs.passthroughApps
                )

                titleExclusionSection

                includedAppsSection
    }

    private func loadOpenWindows() {
        if let snap = WindowStore.shared.current {
            openWindows = snap.windows.allWindows
            if snap.age < 3 { return }
        }
        WindowStore.shared.refresh { snap in
            openWindows = snap.windows.allWindows
        }
    }

    private var advancedSection: some View {
        section("Advanced") {
            VStack(spacing: 0) {
                sliderRow("Picker activation delay",
                          "Hold the hotkey this long before the picker appears. A quick tap switches to your previous window without showing it. \(Int(prefs.pickerActivationDelay))ms",
                          value: $prefs.pickerActivationDelay, in: 0...300, step: 10)
                SettingsDivider(inset: SettingsStyle.rowInset)
                toggleRow("Reverse with Shift tap",
                          "While holding the hotkey, press Shift to step backward, or hold it to keep going. ⇧-Tab still works too.",
                          $prefs.shiftTapReverses)
                SettingsDivider(inset: SettingsStyle.rowInset)
                toggleRow("Reverse with ⌘`",
                          "While the picker is open, ⌘` steps backward.",
                          $prefs.backtickReverses)
                SettingsDivider(inset: SettingsStyle.rowInset)
                row(title: "Show picker on",
                    detail: "Mouse: the screen under the cursor. Active: the screen with the focused window. Primary: your main display.") {
                    Picker("Show picker on", selection: $prefs.pickerDisplay) {
                        ForEach(SwitchPreferences.PickerDisplay.allCases) { d in
                            Text(d.label).tag(d)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 190)
                }
            }
        }
    }

    private var blurPreview: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.36, green: 0.42, blue: 0.92),
                    Color(red: 0.86, green: 0.44, blue: 0.78),
                    Color(red: 0.98, green: 0.68, blue: 0.42)
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            HStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color.white.opacity(0.18))
                        .frame(width: 46, height: 34)
                }
            }
            .padding(14)
            .background {
                BlackGlassSurface(
                    shape: RoundedRectangle(cornerRadius: 10, style: .continuous),
                    look: prefs.backgroundBlur.look
                )
            }
            .padding(18)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 110)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var crossSpaceSection: some View {
        section("Cross-Space") {
            VStack(spacing: 0) {
                toggleRow("Show cross-Space windows",
                          "Include windows on other Spaces. Picking one takes you to it.",
                          $prefs.showCrossSpace)
                SettingsDivider(inset: SettingsStyle.rowInset)
                toggleRow("Mix by recent use",
                          "Sort all windows together by recency instead of grouping by Space.",
                          $prefs.mruMixSpaces)
            }
        }
    }

    private var panelWidthDetail: String {
        let points = Int((prefs.verticalList
            ? max(SwitchPreferences.minListPanelWidth, SwitchPreferences.defaultListPanelWidth * prefs.panelWidthScale)
            : SwitchPreferences.defaultGridPanelWidth * prefs.panelWidthScale).rounded())
        let layout = prefs.verticalList ? "list" : "grid"
        return "Width of the picker, independent of thumbnail size. \(points)pt (\(layout))"
    }

    private func resetSizing() {
        prefs.gridColumns = SwitchPreferences.defaultGridColumns
        prefs.maxListRows = SwitchPreferences.defaultMaxListRows
        prefs.maxGridRows = SwitchPreferences.defaultMaxGridRows
        prefs.panelWidthScale = SwitchPreferences.defaultPanelWidthScale
        prefs.thumbnailHeight = SwitchPreferences.defaultThumbnailHeight
        prefs.appIconSize = SwitchPreferences.defaultAppIconSize
    }

    private var appOrderList: some View {
        let apps = orderedPickerApps()
        return VStack(alignment: .leading, spacing: 6) {
            Text("Drag to reorder. Unranked apps fall to the bottom alphabetically.")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
            if apps.isEmpty {
                Text("No windows open right now.")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.tertiary)
            } else {
                VStack(spacing: 2) {
                    ForEach(apps, id: \.self) { name in
                        appOrderRow(name: name)
                            .onDrag {
                                draggedApp = name
                                return NSItemProvider(object: name as NSString)
                            }
                            .onDrop(of: [.text], delegate: AppOrderDropDelegate(
                                item: name,
                                current: $draggedApp,
                                apps: apps,
                                // Keep the rank of apps with no window open right now.
                                commit: { order in prefs.appOrder = order + prefs.appOrder.filter { !order.contains($0) } }
                            ))
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func appOrderRow(name: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .font(.system(size: 11.5, weight: .medium))
            if let icon = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == name })?.icon {
                Image(nsImage: icon).resizable().frame(width: 18, height: 18)
            }
            Text(name).font(.system(size: 12))
            Spacer()
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(draggedApp == name ? Color.accentColor.opacity(0.10) : Color.clear)
        )
    }

    private func orderedPickerApps() -> [String] {
        let names = Set(openWindows.map(\.appName))
        let ranked = prefs.appOrder.filter { names.contains($0) }
        let unranked = names.subtracting(ranked).sorted { $0.lowercased() < $1.lowercased() }
        return ranked + unranked
    }

    @State private var newTitleExclusion = ""
    @State private var newIncludedApp = ""

    private var titleExclusionSection: some View {
        stringListSection("Excluded titles",
                          caption: "Windows whose title contains any of these won't appear in the picker. Untitled windows match their app name.",
                          emptyText: "Nothing excluded.",
                          placeholder: "Add title text, press Return",
                          items: $prefs.titleExclusions, draft: $newTitleExclusion)
    }

    private var includedAppsSection: some View {
        stringListSection("Always include apps",
                          caption: "Menu bar apps are left out. Windows of apps whose name contains any of these are listed anyway.",
                          emptyText: "None.",
                          placeholder: "Add app name, press Return",
                          items: $prefs.includedAppNames, draft: $newIncludedApp)
    }

    private func stringListSection(_ title: String, caption: String, emptyText: String, placeholder: String,
                                   items: Binding<[String]>, draft: Binding<String>) -> some View {
        section(title) {
            VStack(alignment: .leading, spacing: 10) {
                Text(caption)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                if items.wrappedValue.isEmpty {
                    Text(emptyText)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.tertiary)
                        .padding(.vertical, 4)
                } else {
                    VStack(spacing: 4) {
                        ForEach(items.wrappedValue, id: \.self) { text in
                            HStack(spacing: 8) {
                                Text(text).font(.system(size: 12))
                                Spacer()
                                Button {
                                    items.wrappedValue.removeAll { $0 == text }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 4)
                            .padding(.horizontal, 6)
                        }
                    }
                }
                TextField(placeholder, text: draft)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5, weight: .medium))
                    .frame(width: 260)
                    .onSubmit {
                        let t = draft.wrappedValue.trimmingCharacters(in: .whitespaces)
                        guard !t.isEmpty, !items.wrappedValue.contains(t) else { return }
                        items.wrappedValue.append(t)
                        draft.wrappedValue = ""
                    }
            }
            .padding(14)
        }
    }

    private func appListSection(_ title: String, caption: String, emptyText: String, apps: Binding<Set<String>>) -> some View {
        section(title) {
            VStack(alignment: .leading, spacing: 10) {
                Text(caption)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                if apps.wrappedValue.isEmpty {
                    Text(emptyText)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.tertiary)
                        .padding(.vertical, 4)
                } else {
                    VStack(spacing: 4) {
                        ForEach(Array(apps.wrappedValue).sorted(by: { sortKey($0) < sortKey($1) }), id: \.self) { bid in
                            appRow(bundleID: bid) { apps.wrappedValue.remove(bid) }
                        }
                    }
                }
                Menu {
                    ForEach(addableApps(excluding: apps.wrappedValue), id: \.bundleIdentifier) { app in
                        Button {
                            if let bid = app.bundleIdentifier {
                                apps.wrappedValue.insert(bid)
                            }
                        } label: {
                            if let icon = app.icon {
                                Image(nsImage: icon)
                            }
                            Text(app.localizedName ?? app.bundleIdentifier ?? "—")
                        }
                    }
                } label: {
                    Text("+ Add app")
                        .font(.system(size: 11, weight: .medium))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            .padding(14)
        }
    }

    private func appRow(bundleID: String, onRemove: @escaping () -> Void) -> some View {
        let (name, icon) = appInfo(for: bundleID)
        return HStack(spacing: 8) {
            if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 18, height: 18)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 12))
                Text(bundleID)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            Spacer()
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
    }

    /// Apps with a window open that aren't in the list yet, one entry per bundle ID.
    private func addableApps(excluding taken: Set<String>) -> [NSRunningApplication] {
        // By bundle ID, not pid: Steam's windows belong to its helper's pid (#206).
        let bids = Set(openWindows.compactMap(\.bundleID))
        var seen = taken
        if let own = Bundle.main.bundleIdentifier { seen.insert(own) }
        return NSWorkspace.shared.runningApplications
            .filter { app in app.bundleIdentifier.map { bids.contains($0) && seen.insert($0).inserted } ?? false }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }

    private static var appInfoCache: [String: (name: String, icon: NSImage?)] = [:]

    private func appInfo(for bid: String) -> (name: String, icon: NSImage?) {
        if let cached = Self.appInfoCache[bid] { return cached }
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid)
        let icon = url.map { NSWorkspace.shared.icon(forFile: $0.path) }
        let name = url.flatMap { Bundle(url: $0)?.infoDictionary?["CFBundleName"] as? String }
            ?? url?.deletingPathExtension().lastPathComponent
            ?? bid
        let info = (name, icon)
        Self.appInfoCache[bid] = info
        return info
    }

    private func sortKey(_ bid: String) -> String {
        appInfo(for: bid).name.lowercased()
    }

    @ViewBuilder
    private var appearanceSections: some View {
                section("Glass") {
                    VStack(spacing: 0) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Base")
                                .font(.system(size: 13, weight: .semibold))
                            SettingsPillPicker(
                                options: GlassBase.allCases,
                                selection: $prefs.glassBase,
                                title: { $0.label }
                            )
                            Text(prefs.glassBase.detail)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        toggleRow("Glass cards",
                                  "Window cards, rows, tabs, and the cards in Settings are liquid glass. Off gives flat cards.",
                                  $prefs.glassCards)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        VStack(spacing: 0) {
                            row(title: "Card glass", detail: prefs.cardGlass.detail) {
                                SettingsPillPicker(
                                    options: CardGlass.allCases,
                                    selection: $prefs.cardGlass,
                                    title: { $0.label }
                                )
                            }
                            SettingsDivider(inset: SettingsStyle.rowInset)
                            sliderRow("Card tint", "How much white the glass picks up. Zero is pure glass.",
                                      value: $prefs.cardGlassTint, in: 0...0.35, step: 0.01)
                        }
                        .disabled(!prefs.glassCards)
                        .opacity(prefs.glassCards ? 1 : 0.45)
                    }
                }

                section("Shape") {
                    VStack(spacing: 0) {
                        SettingsCornerRow(prefs: prefs)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        sliderRow("Card corners", "How round the window cards and rows are.",
                                  value: $prefs.cardCornerRadius, in: 6...34, step: 1)
                    }
                }

                section("Accent") {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 14) {
                            ForEach(SwitchPreferences.AccentChoice.soft) { choice in
                                accentSwatch(choice)
                            }
                        }
                        HStack(spacing: 14) {
                            ForEach(SwitchPreferences.AccentChoice.vivid) { choice in
                                accentSwatch(choice)
                            }
                        }
                        Text(prefs.accent.label)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        Text("Accent shows up in the selection highlight and across this Settings window.")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .padding(14)
                }

                section("Background") {
                    VStack(alignment: .leading, spacing: 12) {
                        SettingsPillPicker(
                            options: SwitchPreferences.BackgroundBlur.allCases,
                            selection: $prefs.backgroundBlur,
                            title: { $0.label }
                        )
                        blurPreview
                        Text("How solid the dark glass behind the picker is. Lighter lets more of the desktop through.")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .disabled(prefs.glassBase == .solid)
                    .opacity(prefs.glassBase == .solid ? 0.45 : 1)
                }

                section("Picker") {
                    VStack(spacing: 0) {
                        toggleRow("Reduce motion",
                                  "Turn off picker fade, selection movement, and other switcher animations.",
                                  $prefs.disableAnimations)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        sliderRow("Scroll speed", "How fast the picker scrolls with a mouse wheel or trackpad. \(String(format: "%.1f", prefs.scrollSpeed))x",
                                  value: $prefs.scrollSpeed, in: 1...4, step: 0.1)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        toggleRow("Show thumbnails",
                                  "Capture window previews in the picker. The iPhone Screen page is separate.",
                                  $prefs.showThumbnails)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        toggleRow("Show stoplights on thumbnails",
                                  "Red/yellow/green buttons to close, minimize, or zoom each window. ⌘W closes the selected window either way.",
                                  $prefs.showStoplights)
                            .inert(prefs.disableMouse)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        toggleRow("Show quit button",
                                  "A purple button next to the stoplights that quits the window's app.",
                                  $prefs.showQuitButton)
                            .inert(!prefs.showStoplights || prefs.disableMouse)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        toggleRow("Show notification badges",
                                  "The count from each app's Dock icon, on its icon in the picker.",
                                  $prefs.showDockBadges)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        toggleRow("Show window title first",
                                  "Put the window title ahead of the app name in each tile and row.",
                                  $prefs.showTitleFirst)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        toggleRow("Title pills",
                                  "Card titles sit on a dark pill so they stay readable on glass, and a long title scrolls on the selected card.",
                                  $prefs.titlePills)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        toggleRow("Lighter picker in Low Power Mode",
                                  "While macOS Low Power Mode is on, the picker opens faster: frosted glass, flat cards, small previews, no animation, and slower refreshes.",
                                  $prefs.lowPowerLite)
                    }
                }

                section("Vertical mode") {
                    VStack(spacing: 0) {
                        toggleRow("Vertical list",
                                  "One window per row instead of a grid.",
                                  $prefs.verticalList)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        toggleRow("Show preview",
                                  "Window thumbnail at the trailing edge of each row, here and in the Spaces picker.",
                                  $prefs.verticalShowPreview)
                            .inert(!prefs.showThumbnails)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        toggleRow("Show stoplights",
                                  "Close/minimize/zoom buttons inside each row.",
                                  $prefs.verticalShowStoplights)
                            .inert(!prefs.verticalList || !prefs.showStoplights || prefs.disableMouse)
                    }
                }

                section("Sizing") {
                    VStack(spacing: 0) {
                        intSliderRow("Columns", "Number of columns in the grid view. \(prefs.gridColumns)",
                                     value: $prefs.gridColumns, in: 3...6)
                            .inert(prefs.verticalList)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        intSliderRow("Grid rows", "Rows visible at once in the grid view. \(prefs.maxGridRows)",
                                     value: $prefs.maxGridRows, in: 2...10)
                            .inert(prefs.verticalList)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        intSliderRow("List rows", "Rows visible at once in the list view and the Spaces picker. \(prefs.maxListRows)",
                                     value: $prefs.maxListRows, in: 4...20)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        sliderRow("Panel width", panelWidthDetail, value: $prefs.panelWidthScale,
                                  in: SwitchPreferences.minPanelWidthScale...SwitchPreferences.maxPanelWidthScale, step: 0.05)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        sliderRow("Thumbnail size", "Height of each window preview. \(Int(prefs.thumbnailHeight))pt",
                                  value: $prefs.thumbnailHeight, in: 80...300, step: 5)
                            .inert(prefs.verticalList || !prefs.showThumbnails)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        sliderRow("App icon size", "Size of the app icon on each tile and list row. \(Int(prefs.appIconSize))pt",
                                  value: $prefs.appIconSize, in: 20...48, step: 2)
                        SettingsDivider(inset: SettingsStyle.rowInset)
                        row(title: "Reset sizing",
                            detail: "Restore panel width, columns, rows, thumbnail size, and app icon size.") {
                            Button("Reset") {
                                resetSizing()
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }

    }

    // MARK: - Building blocks

    private func sliderRow(_ title: String, _ detail: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double) -> some View {
        row(title: title, detail: detail) {
            Slider(value: value, in: range, step: step) { Text(title) }
                .labelsHidden()
                .frame(width: 170)
                .tint(prefs.accent.color)
        }
    }

    private func intSliderRow(_ title: String, _ detail: String, value: Binding<Int>, in range: ClosedRange<Double>) -> some View {
        sliderRow(title, detail, value: Binding(
            get: { Double(value.wrappedValue) },
            set: { value.wrappedValue = Int($0.rounded()) }
        ), in: range, step: 1)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        SettingsSection(title: title) {
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .settingsCard()
        }
    }

    private func row<Trailing: View>(title: String, detail: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        SettingsRow(title: title, detail: detail) { trailing() }
    }

    private func toggleRow(_ title: String, _ detail: String, _ isOn: Binding<Bool>) -> some View {
        SettingsToggleRow(title: title, detail: detail, isOn: isOn)
    }

    private func hotkeyRow(_ label: String, rows: [(String, HotkeyConfig.Slot)], detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 12) {
                Text(label)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 100, alignment: .leading)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(rows, id: \.1) { sub in
                        hotkeyBindingRow(row: label, label: sub.0, slot: sub.1)
                    }
                }
                Spacer()
            }
            if let detail {
                Text(detail)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 112)
            }
        }
    }

    private func hotkeyBindingRow(row: String, label: String, slot: HotkeyConfig.Slot) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 76, alignment: .leading)
            KeyRecorderField(
                initialBinding: model.bindings[slot] ?? HotkeyBinding(keyCode: 0, modifiersRaw: 0),
                onCapture: { applyHotkey($0, to: slot) },
                accent: prefs.accent.color,
                placeholder: "Not set",
                accessibilityName: "\(row) \(label) shortcut"
            )
            .frame(width: 150, height: 28)
            if model.bindings[slot] != nil {
                Button { applyHotkey(nil, to: slot) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear \(label.lowercased()) shortcut")
            }
        }
        .frame(height: 28)
    }

    private func accentSwatch(_ choice: SwitchPreferences.AccentChoice) -> some View {
        let active = prefs.accent == choice
        return Button {
            prefs.accent = choice
        } label: {
            ZStack {
                Circle().fill(choice.color)
                if active {
                    Circle()
                        .stroke(Color.primary.opacity(0.9), lineWidth: 2)
                        .padding(-3)
                }
            }
            .frame(width: 26, height: 26)
        }
        .buttonStyle(.plain)
        .help(choice.label)
        .accessibilityLabel(choice.label)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    @discardableResult
    private func applyHotkey(_ b: HotkeyBinding?, to slot: HotkeyConfig.Slot) -> Bool {
        guard let b else {
            rejectMessage = nil
            model.update(slot, nil)
            return true
        }
        if let msg = HotkeyValidator.reject(keyCode: b.keyCode, flags: b.cgFlags) {
            rejectMessage = msg
            return false
        }
        if model.bindings.contains(where: { $0.key != slot && $0.value.conflicts(with: b) }) {
            rejectMessage = "That shortcut is already assigned."
            return false
        }
        rejectMessage = nil
        model.update(slot, b)
        return true
    }
}

private struct AppOrderDropDelegate: DropDelegate {
    let item: String
    @Binding var current: String?
    let apps: [String]
    let commit: ([String]) -> Void

    func dropEntered(info: DropInfo) {
        guard let from = current, from != item,
              let src = apps.firstIndex(of: from),
              let dst = apps.firstIndex(of: item) else { return }
        var next = apps
        next.remove(at: src)
        next.insert(from, at: dst)
        commit(next)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        current = nil
        return true
    }
}

private extension View {
    /// Greys out a setting that has no effect in the current configuration.
    func inert(_ off: Bool) -> some View { disabled(off).opacity(off ? 0.5 : 1) }
}
