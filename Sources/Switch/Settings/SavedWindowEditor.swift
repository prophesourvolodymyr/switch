import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SavedWindowEditor: View {
    let target: SavedWindowEditorTarget
    @Environment(\.dismiss) private var dismiss
    @Environment(\.settingsAccent) private var accent
    @ObservedObject private var store = SavedWindowStore.shared
    @State private var names: [String]
    @State private var typed = ""
    @State private var kind: SavedWindowKind
    @State private var bundleID: String
    @State private var appName: String
    @State private var title: String
    @State private var url: String
    @State private var siteMatch: SiteMatch
    @State private var path: String
    @State private var matchText: String
    @State private var typedNote: String?

    private let existingID: UUID?

    private static let browserIDs = [
        "com.apple.Safari",
        "com.google.Chrome",
        "company.thebrowser.Browser",
        "company.thebrowser.dia",
        "com.brave.Browser",
        "com.microsoft.edgemac",
        "com.vivaldi.Vivaldi",
    ]

    private static var projectAppIDs: [String] {
        Array(TerminalProjects.bundleIDs.union(EditorProjects.bundleIDs)) + ["dev.zed.Zed", "com.apple.dt.Xcode"]
    }

    init(target: SavedWindowEditorTarget) {
        self.target = target
        switch target {
        case .edit(let window):
            existingID = window.id
            _names = State(initialValue: window.names)
            _kind = State(initialValue: window.kind)
            _bundleID = State(initialValue: window.bundleID)
            _appName = State(initialValue: window.appName)
            _title = State(initialValue: window.title)
            _url = State(initialValue: window.url ?? "")
            _siteMatch = State(initialValue: window.siteMatch)
            _path = State(initialValue: window.path ?? "")
            _matchText = State(initialValue: window.matchText ?? "")
        case .new(let kind):
            existingID = nil
            _names = State(initialValue: [])
            _kind = State(initialValue: kind)
            _bundleID = State(initialValue: "")
            _appName = State(initialValue: "")
            _title = State(initialValue: "")
            _url = State(initialValue: "")
            _siteMatch = State(initialValue: .page)
            _path = State(initialValue: "")
            _matchText = State(initialValue: "")
        case .record(let record):
            existingID = nil
            _names = State(initialValue: [])
            _kind = State(initialValue: .project)
            _bundleID = State(initialValue: record.bundleID)
            _appName = State(initialValue: record.appName)
            _title = State(initialValue: record.name)
            _url = State(initialValue: "")
            _siteMatch = State(initialValue: .page)
            _path = State(initialValue: record.path)
            _matchText = State(initialValue: record.name)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(heading)
                .font(.system(size: 20, weight: .heavy))
                .foregroundStyle(Color.white)
            namesEditor
            fields
            buttons
        }
        .padding(22)
        .frame(width: 480)
        .environment(\.colorScheme, .dark)
        .onAppear(perform: applyDefaults)
    }

    private var heading: String {
        switch target {
        case .edit: "Edit \(kind.label.lowercased())"
        case .new(let kind): "New \(kind.label.lowercased())"
        case .record: "Name this project"
        }
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .heavy))
            .foregroundStyle(SettingsStyle.secondary)
    }

    private func field(_ text: Binding<String>, prompt: String) -> some View {
        TextField(prompt, text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(Capsule().fill(SettingsStyle.sunken))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
    }

    private var namesEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            fieldLabel("Names you type in the picker")
            if !names.isEmpty {
                ChipFlow(spacing: 6) {
                    ForEach(names, id: \.self) { name in
                        nameChip(name)
                    }
                }
            }
            field($typed, prompt: "Add a name, then press Return")
                .onSubmit(addTyped)
                .onChange(of: typed) { _, new in filterTyped(new) }
            Text(note ?? "Letters, spaces, - and . only. Digits pick windows by number in the picker.")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(note == nil ? SettingsStyle.tertiary : SettingsStyle.attention)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func nameChip(_ name: String) -> some View {
        HStack(spacing: 6) {
            Text(name)
                .font(.system(size: 12.5, weight: .bold))
                .lineLimit(1)
            Button {
                names.removeAll { $0 == name }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .heavy))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(name)")
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, 11)
        .frame(height: 28)
        .background(Capsule().fill(accent.opacity(0.45)))
        .overlay(Capsule().strokeBorder(accent.opacity(0.75), lineWidth: 1))
    }

    private var note: String? {
        if let typedNote { return typedNote }
        let pending = typed.isEmpty ? names : names + [typed]
        for name in pending {
            if let owner = store.owner(ofName: name, excluding: existingID) {
                return "“\(name)” moves here from \(owner.displayName)."
            }
        }
        return nil
    }

    @ViewBuilder
    private var fields: some View {
        switch kind {
        case .website: websiteFields
        case .project: projectFields
        case .app: appFields
        }
    }

    private var websiteFields: some View {
        VStack(alignment: .leading, spacing: 12) {
            fieldLabel("Address")
            field($url, prompt: "https://github.com/org/repo")
            HStack(spacing: 10) {
                fieldLabel("Browser")
                appMenu(choices: browserChoices)
                Spacer(minLength: 0)
            }
            fieldLabel("Counts as open when a tab shows")
            SettingsPillPicker(options: SiteMatch.allCases, selection: $siteMatch, title: { $0.label })
        }
    }

    private var projectFields: some View {
        VStack(alignment: .leading, spacing: 12) {
            fieldLabel("Folder")
            HStack(spacing: 8) {
                field($path, prompt: "~/dev/project")
                Button("Choose…", action: chooseFolder)
                    .buttonStyle(SettingsPillButtonStyle(height: 30))
            }
            HStack(spacing: 10) {
                fieldLabel("Opens in")
                appMenu(choices: projectChoices)
                Spacer(minLength: 0)
            }
            fieldLabel("Counts as open when a window title contains")
            field($matchText, prompt: "the project name")
            Text("Without a folder it can focus an open window but not reopen a closed one.")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(SettingsStyle.tertiary)
        }
    }

    private var appFields: some View {
        HStack(spacing: 10) {
            fieldLabel("App")
            appMenu(choices: runningChoices)
            Spacer(minLength: 0)
        }
    }

    private var browserChoices: [LauncherApp] {
        withCurrent(Self.browserIDs.compactMap { LauncherCatalog.app(bundleID: $0) })
    }

    private var projectChoices: [LauncherApp] {
        let apps = Self.projectAppIDs.compactMap { LauncherCatalog.app(bundleID: $0) }
        return withCurrent(apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending })
    }

    private var runningChoices: [LauncherApp] {
        withCurrent(LauncherCatalog.runningApps())
    }

    private func withCurrent(_ apps: [LauncherApp]) -> [LauncherApp] {
        guard !bundleID.isEmpty, !apps.contains(where: { $0.bundleID == bundleID }),
              let current = LauncherCatalog.app(bundleID: bundleID) else { return apps }
        return [current] + apps
    }

    private func appMenu(choices: [LauncherApp]) -> some View {
        Menu {
            ForEach(choices, id: \.bundleID) { app in
                Button {
                    select(app)
                } label: {
                    if app.bundleID == bundleID {
                        Label(app.name, systemImage: "checkmark")
                    } else {
                        Text(app.name)
                    }
                }
            }
            Divider()
            Button("Choose app…", action: chooseApp)
        } label: {
            HStack(spacing: 8) {
                if let icon = AppIcons.icon(bundleID: bundleID, pid: 0) {
                    Image(nsImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 18, height: 18)
                }
                Text(appName.isEmpty ? "Choose…" : appName)
                    .font(.system(size: 13, weight: .bold))
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9.5, weight: .heavy))
            }
            .foregroundStyle(Color.white.opacity(0.9))
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(Capsule().fill(SettingsStyle.sunken))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
            .contentShape(Capsule())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            Spacer(minLength: 0)
            Button("Cancel") { dismiss() }
                .buttonStyle(SettingsPillButtonStyle(height: 32))
                .keyboardShortcut(.cancelAction)
            Button("Save", action: save)
                .buttonStyle(SettingsPillButtonStyle(prominent: true, height: 32))
                .disabled(!canSave)
        }
    }

    private var canSave: Bool {
        let hasName = !names.isEmpty || LauncherNames.clean(typed) != nil
        guard hasName, !bundleID.isEmpty else { return false }
        return kind != .website || SiteURL.normalized(url) != nil
    }

    private func applyDefaults() {
        guard bundleID.isEmpty else { return }
        let preferred: [String]
        switch kind {
        case .website:
            let fallback = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)
                .flatMap { Bundle(url: $0)?.bundleIdentifier }
            preferred = (fallback.map { [$0] } ?? []) + Self.browserIDs
        case .project:
            preferred = ["com.mitchellh.ghostty", "com.apple.Terminal"] + Self.projectAppIDs
        case .app:
            return
        }
        if let app = preferred.lazy.compactMap({ LauncherCatalog.app(bundleID: $0) }).first { select(app) }
    }

    private func select(_ app: LauncherApp) {
        bundleID = app.bundleID
        appName = app.name
        if kind == .app { title = app.name }
    }

    private func addTyped() {
        defer {
            typed = ""
            typedNote = nil
        }
        guard let name = LauncherNames.clean(typed), names.count < LauncherNames.maxPerWindow else { return }
        if !names.contains(where: { LauncherNames.key($0) == LauncherNames.key(name) }) { names.append(name) }
    }

    private func filterTyped(_ text: String) {
        if text.contains(",") {
            let parts = text.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            for part in parts.dropLast() {
                typed = part
                addTyped()
            }
            typed = parts.last ?? ""
            return
        }
        let kept = String(text.filter(LauncherNames.isTypable))
        typedNote = kept.count < text.count ? "Digits and symbols are skipped: the picker types letters, spaces, - and . only." : nil
        if kept != text { typed = kept }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.begin { response in
            guard response == .OK, let picked = panel.url else { return }
            path = picked.path
            if matchText.isEmpty { matchText = picked.lastPathComponent }
            if title.isEmpty { title = picked.lastPathComponent }
        }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Choose"
        panel.begin { response in
            guard response == .OK, let picked = panel.url, let id = Bundle(url: picked)?.bundleIdentifier else { return }
            let name = FileManager.default.displayName(atPath: picked.path).replacingOccurrences(of: ".app", with: "")
            bundleID = id
            appName = name
            if kind == .app { title = name }
        }
    }

    private func save() {
        addTyped()
        let folder = path.trimmingCharacters(in: .whitespaces)
        let expanded = folder.isEmpty ? nil : (folder as NSString).expandingTildeInPath
        let match = matchText.trimmingCharacters(in: .whitespaces)
        let normalizedURL = kind == .website ? SiteURL.normalized(url) : nil
        let displayTitle: String
        switch kind {
        case .website: displayTitle = title.isEmpty ? (normalizedURL.flatMap { SiteURL.parts($0)?.host } ?? appName) : title
        case .project: displayTitle = title.isEmpty ? (expanded.map { ($0 as NSString).lastPathComponent } ?? appName) : title
        case .app: displayTitle = appName
        }
        let draft = SavedWindowDraft(
            kind: kind,
            bundleID: bundleID,
            appName: appName,
            title: displayTitle,
            url: normalizedURL,
            siteMatch: siteMatch,
            path: kind == .project ? expanded : nil,
            matchText: kind == .project && !match.isEmpty ? match : nil
        )
        store.save(draft: draft, names: names, replacing: existingID)
        dismiss()
    }
}
