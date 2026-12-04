import SwiftUI

struct LauncherSettingsView: View {
    @ObservedObject var prefs: SwitchPreferences
    @State private var apps: [LauncherApp] = []
    @State private var showingPicker = false
    @Environment(\.settingsAccent) private var accent

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            preview
            HStack(spacing: 10) {
                Button {
                    showingPicker = true
                } label: {
                    Label("Add app", systemImage: "plus")
                }
                .buttonStyle(SettingsPillButtonStyle(prominent: true, height: 30))
                .popover(isPresented: $showingPicker, arrowEdge: .bottom) {
                    LauncherAppPicker(prefs: prefs)
                }
                if !prefs.launcherBundleIDs.isEmpty {
                    Button("Remove all") {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { prefs.launcherBundleIDs = [] }
                    }
                    .buttonStyle(SettingsPillButtonStyle(height: 30))
                }
                Spacer(minLength: 0)
            }
            Text(prefs.launcherBundleIDs.isEmpty
                 ? "No apps yet, so the launcher row stays hidden. Add the apps you want one keystroke away."
                 : "Shown under the picker as icons only. Press ⇧↓ to move into the row, ⇧↑ to come back, Return to open.")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(SettingsStyle.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .onAppear(perform: reload)
        .onChange(of: prefs.launcherBundleIDs) { _, _ in reload() }
    }

    private func reload() {
        apps = LauncherCatalog.apps(for: prefs.launcherBundleIDs)
    }

    private var preview: some View {
        let shape = RoundedRectangle(cornerRadius: prefs.baseCornerRadius, style: .continuous)
        return MiniStage {
            Group {
                if apps.isEmpty {
                    Text("Your launcher row appears here")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.85))
                        .padding(.horizontal, 22)
                        .frame(height: PickerLayout.launcherHeight)
                        .background { BlackGlassSurface(shape: shape, look: SwitchPreferences.BackgroundBlur.medium.look) }
                        .clipShape(shape)
                } else {
                    HStack(spacing: LauncherStrip.spacing) {
                        ForEach(apps) { app in
                            LauncherEditorIcon(app: app) { remove(app) } onMove: { id in move(id, before: app.bundleID) }
                        }
                    }
                    .padding(.horizontal, LauncherStrip.horizontalPadding)
                    .frame(height: PickerLayout.launcherHeight)
                    .background {
                        BlackGlassSurface(
                            shape: shape,
                            hold: 0,
                            featherEnd: 0.30,
                            tint: Color.black.opacity(0.10),
                            edge: .top,
                            readability: 0,
                            strength: 0.85
                        )
                    }
                    .clipShape(shape)
                }
            }
            .padding(.vertical, 26)
        }
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        .environment(\.colorScheme, .dark)
    }

    private func remove(_ app: LauncherApp) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            prefs.launcherBundleIDs.removeAll { $0 == app.bundleID }
        }
    }

    private func move(_ id: String, before target: String) {
        var ids = prefs.launcherBundleIDs
        guard id != target, let from = ids.firstIndex(of: id), let to = ids.firstIndex(of: target) else { return }
        ids.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { prefs.launcherBundleIDs = ids }
    }
}

private struct LauncherEditorIcon: View {
    let app: LauncherApp
    let onRemove: () -> Void
    let onMove: (String) -> Void
    @State private var hovering = false

    var body: some View {
        Image(nsImage: app.icon)
            .resizable()
            .interpolation(.high)
            .frame(width: LauncherStrip.iconSize, height: LauncherStrip.iconSize)
            .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
            .scaleEffect(hovering ? 1.08 : 1)
            .overlay(alignment: .topTrailing) {
                if hovering {
                    Button(action: onRemove) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 15, weight: .bold))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Color.black.opacity(0.7))
                    }
                    .buttonStyle(.plain)
                    .offset(x: 7, y: -7)
                    .accessibilityLabel("Remove \(app.name)")
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
            .draggable(app.bundleID)
            .dropDestination(for: String.self) { items, _ in
                guard let id = items.first else { return false }
                onMove(id)
                return true
            }
            .help(app.name)
            .accessibilityLabel(app.name)
    }
}

private struct LauncherAppPicker: View {
    @ObservedObject var prefs: SwitchPreferences
    @State private var query = ""
    @State private var installed: [LauncherApp] = []
    @State private var running: [LauncherApp] = []
    @FocusState private var searchFocused: Bool

    private var filtered: [LauncherApp] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return installed }
        return installed.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(SettingsStyle.secondary)
                TextField("Search apps", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5, weight: .medium))
                    .focused($searchFocused)
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(Capsule().fill(Color.white.opacity(0.08)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if query.isEmpty, !running.isEmpty {
                        section("Running", apps: running)
                    }
                    section(query.isEmpty ? "All apps" : "Results", apps: filtered)
                    if installed.isEmpty {
                        ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(.top, 8)
                    }
                }
            }
            .frame(height: 320)
        }
        .padding(14)
        .frame(width: 400)
        .environment(\.colorScheme, .dark)
        .task {
            running = LauncherCatalog.runningApps()
            installed = await LauncherCatalog.installedApps()
            searchFocused = true
        }
    }

    private func section(_ title: String, apps: [LauncherApp]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(SettingsStyle.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 8)], spacing: 8) {
                ForEach(apps) { app in
                    cell(app)
                }
            }
        }
    }

    private func cell(_ app: LauncherApp) -> some View {
        let added = prefs.launcherBundleIDs.contains(app.bundleID)
        return Button {
            SwitchHaptics.tick()
            withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                if added {
                    prefs.launcherBundleIDs.removeAll { $0 == app.bundleID }
                } else {
                    prefs.launcherBundleIDs.append(app.bundleID)
                }
            }
        } label: {
            VStack(spacing: 5) {
                Image(nsImage: app.icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 40, height: 40)
                    .overlay(alignment: .bottomTrailing) {
                        if added {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 14, weight: .bold))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Color.green)
                                .offset(x: 5, y: 5)
                        }
                    }
                Text(app.name)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(added ? 0.14 : 0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(SettingsPressStyle(scale: 0.95))
        .accessibilityLabel(added ? "Remove \(app.name)" : "Add \(app.name)")
    }
}
