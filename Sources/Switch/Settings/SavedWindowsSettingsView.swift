import AppKit
import SwiftUI

struct ChipFlow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        let result = arrange(width: bounds.width, subviews: subviews)
        for (index, origin) in result.origins.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, origins: [CGPoint]) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return (CGSize(width: width.isFinite ? min(widest, width) : widest, height: y + rowHeight), origins)
    }
}

enum SavedWindowEditorTarget: Identifiable {
    case edit(SavedWindow)
    case new(SavedWindowKind)
    case record(ProjectRecord)

    var id: String {
        switch self {
        case .edit(let window): "edit-\(window.id.uuidString)"
        case .new(let kind): "new-\(kind.rawValue)"
        case .record(let record): "record-\(record.id)"
        }
    }
}

struct SavedWindowsSettingsView: View {
    @ObservedObject private var store = SavedWindowStore.shared
    @ObservedObject private var history = ProjectHistory.shared
    @ObservedObject private var prefs = SwitchPreferences.shared
    @Environment(\.toshSurfaceMode) private var mode
    @State private var editor: SavedWindowEditorTarget?
    @State private var live: [UUID: Bool] = [:]
    @State private var pendingDelete: SavedWindow?
    @State private var confirmClear = false
    @State private var showAllProjects = false

    private static let recentLimit = 12

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsStyle.sectionSpacing) {
            windowsSection
            projectsSection
        }
        .task { await refreshLive() }
        .onChange(of: store.windows.map(\.id)) { _, _ in Task { await refreshLive() } }
        .sheet(item: $editor) { target in
            SavedWindowEditor(target: target)
        }
        .confirmationDialog(
            "Delete \(pendingDelete?.displayName ?? "this saved window")?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let pendingDelete { withAnimation(animation) { store.delete(pendingDelete.id) } }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("The names stop working. Nothing that is open is closed.")
        }
        .confirmationDialog("Forget every remembered project?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Forget all", role: .destructive) { withAnimation(animation) { history.clear() } }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var animation: Animation {
        mode.reduceMotion ? SettingsMotion.reducedFade : SettingsMotion.morph
    }

    private var windowsSection: some View {
        SettingsSection(
            title: "Names",
            footer: "Type a name in the picker and press Return. An open window or tab is focused; if it is closed it is opened.",
            accessory: { addMenu }
        ) {
            if store.windows.isEmpty {
                SettingsEmptyState(
                    symbol: "bookmark",
                    title: "Nothing named yet",
                    detail: "In the picker, select a window or tab and press ⇧⌘A to name it (⌘A while the picker is sticky). Then type that name in the search bar and press Return."
                )
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 210, maximum: 300), spacing: 14)], spacing: 14) {
                    ForEach(store.windows) { entry in
                        SavedWindowCard(
                            entry: entry,
                            isOpen: live[entry.id],
                            onOpen: { open(entry) },
                            onEdit: { editor = .edit(entry) },
                            onDelete: { pendingDelete = entry }
                        )
                        .transition(.scale(scale: 0.94).combined(with: .opacity))
                    }
                }
                .animation(animation, value: store.windows.map(\.id))
            }
        }
    }

    private var addMenu: some View {
        Menu {
            Button("Website…", systemImage: "globe") { editor = .new(.website) }
            Button("Project…", systemImage: "folder") { editor = .new(.project) }
            Button("App…", systemImage: "app.dashed") { editor = .new(.app) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .heavy))
                Text("Add")
                    .font(.system(size: 12.5, weight: .bold))
            }
            .foregroundStyle(Color.white)
            .padding(.horizontal, 14)
            .frame(height: 30)
            .background(Capsule().fill(SettingsStyle.sunken))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
            .contentShape(Capsule())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Add a saved window")
    }

    private var shownRecords: [ProjectRecord] {
        let sorted = history.records.sorted { $0.lastSeen > $1.lastSeen }
        return showAllProjects ? sorted : Array(sorted.prefix(Self.recentLimit))
    }

    private var projectsSection: some View {
        SettingsGroup(
            title: "Remembered projects",
            footer: "Kept on this Mac only. When you type a name that matches nothing open, these are offered for reopening."
        ) {
            SettingsToggleRow(
                title: "Remember projects",
                detail: "Notes the folders your terminals and editors have open, so a closed project can be reopened by typing its name.",
                symbol: "clock.arrow.circlepath",
                family: .teal,
                isOn: $prefs.rememberProjects
            )
            if history.records.isEmpty {
                SettingsDivider(inset: SettingsStyle.rowInset)
                Text(prefs.rememberProjects ? "Nothing remembered yet. Projects appear here once a terminal or editor has one open." : "Turned off.")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(SettingsStyle.secondary)
                    .padding(.horizontal, SettingsStyle.rowInset)
                    .padding(.vertical, 14)
            } else {
                ForEach(shownRecords) { record in
                    SettingsDivider(inset: SettingsStyle.rowInset)
                    RememberedProjectRow(
                        record: record,
                        onOpen: { LauncherOpener.open(record) },
                        onName: { editor = .record(record) },
                        onForget: { withAnimation(animation) { history.forget(record.id) } }
                    )
                }
                SettingsDivider(inset: SettingsStyle.rowInset)
                projectFooter
            }
        }
    }

    private var projectFooter: some View {
        HStack(spacing: 10) {
            if history.records.count > Self.recentLimit {
                Button(showAllProjects ? "Show fewer" : "Show all \(history.records.count)") {
                    withAnimation(animation) { showAllProjects.toggle() }
                }
                .buttonStyle(SettingsPillButtonStyle(height: 28))
            }
            Spacer(minLength: 0)
            Button("Forget all") { confirmClear = true }
                .buttonStyle(SettingsPillButtonStyle(destructive: true, height: 28))
        }
        .padding(.horizontal, SettingsStyle.rowInset)
        .padding(.vertical, 10)
    }

    private func open(_ entry: SavedWindow) {
        let windows = WindowStore.shared.current?.windows.allWindows ?? []
        let context = LauncherContext(windows: windows, browserTabs: [], rank: TabRecency.shared.rank)
        let hit = LauncherResolver.hit(entry, name: entry.displayName, context: context)
        LauncherOpener.perform(hit, verifyTabs: true, windows: windows)
        Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await refreshLive()
        }
    }

    private func refreshLive() async {
        let saved = store.windows
        guard !saved.isEmpty else {
            live = [:]
            return
        }
        let rank = TabRecency.shared.rank
        let running = BrowserTabs.runningBundleIDs()
        let windows: [WindowInfo] = await withCheckedContinuation { continuation in
            WindowStore.shared.refresh { continuation.resume(returning: $0.windows.allWindows) }
        }
        let needsTabs = saved.contains { $0.kind == .website }
        let tabs: [BrowserTab] = needsTabs
            ? await Task.detached(priority: .utility) { BrowserTabs.snapshot(running: running) }.value
            : []
        let context = LauncherContext(windows: windows, browserTabs: tabs, rank: rank)
        var result: [UUID: Bool] = [:]
        for entry in saved {
            if case .open = LauncherResolver.action(for: entry, context: context) {
                result[entry.id] = false
            } else {
                result[entry.id] = true
            }
        }
        live = result
    }
}

private struct SavedWindowCard: View {
    let entry: SavedWindow
    let isOpen: Bool?
    let onOpen: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    @ObservedObject private var store = SavedWindowStore.shared
    @Environment(\.settingsAccent) private var accent
    @State private var image: NSImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            preview
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title.isEmpty ? entry.appName : entry.title)
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                Text(entry.summary)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(SettingsStyle.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            ChipFlow(spacing: 6) {
                ForEach(entry.names, id: \.self) { name in
                    SettingsChip(label: name, symbol: "tag.fill", tint: accent)
                }
            }
            Spacer(minLength: 0)
            actions
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .settingsCard(radius: 22)
        .contextMenu {
            Button("Open now", action: onOpen)
            Button("Edit…", action: onEdit)
            Divider()
            Button("Delete…", role: .destructive, action: onDelete)
        }
        .task(id: store.windows.count) { image = store.preview(for: entry.id) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(entry.displayName), \(entry.kind.label), \(entry.summary)")
    }

    private var preview: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return ZStack {
            Color.black.opacity(0.3)
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .padding(6)
            } else if let icon = AppIcons.icon(bundleID: entry.bundleID, pid: 0) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 52, height: 52)
                    .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
            }
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(16.0 / 10.0, contentMode: .fit)
        .clipShape(shape)
        .overlay(alignment: .topLeading) { overlayPill(symbol: entry.kind.symbol, text: entry.kind.label, dot: nil) }
        .overlay(alignment: .topTrailing) {
            if let isOpen {
                overlayPill(symbol: nil, text: isOpen ? "Open" : "Not open", dot: isOpen ? SettingsStyle.good : Color.white.opacity(0.4))
            }
        }
    }

    private func overlayPill(symbol: String?, text: String, dot: Color?) -> some View {
        HStack(spacing: 5) {
            if let dot {
                Circle().fill(dot).frame(width: 7, height: 7)
            }
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 9.5, weight: .heavy))
            }
            Text(text)
                .font(.system(size: 10.5, weight: .heavy))
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.black.opacity(0.55)))
        .padding(8)
    }

    private var actions: some View {
        HStack(spacing: 8) {
            Button("Open", action: onOpen)
                .buttonStyle(SettingsPillButtonStyle(prominent: true, height: 28))
                .fixedSize()
            Button("Edit", action: onEdit)
                .buttonStyle(SettingsPillButtonStyle(height: 28))
            Spacer(minLength: 0)
            Button(action: onDelete) {
                Image(systemName: "trash")
            }
            .buttonStyle(SettingsPillButtonStyle(destructive: true, height: 28))
            .accessibilityLabel("Delete \(entry.displayName)")
        }
    }
}

private struct RememberedProjectRow: View {
    let record: ProjectRecord
    let onOpen: () -> Void
    let onName: () -> Void
    let onForget: () -> Void

    private static let relative: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter
    }()

    private var seenText: String {
        let elapsed = Date().timeIntervalSince(record.lastSeen)
        return elapsed < 60 ? "just now" : Self.relative.localizedString(for: record.lastSeen, relativeTo: Date())
    }

    var body: some View {
        HStack(spacing: 12) {
            if let icon = AppIcons.icon(bundleID: record.bundleID, pid: 0) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 30, height: 30)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(record.name)
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                Text("\(record.abbreviatedPath)  ·  \(record.appName)  ·  \(seenText)")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(SettingsStyle.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Button("Open", action: onOpen)
                .buttonStyle(SettingsPillButtonStyle(height: 28))
            Button("Name it…", action: onName)
                .buttonStyle(SettingsPillButtonStyle(height: 28))
            Button(action: onForget) {
                Image(systemName: "xmark")
            }
            .buttonStyle(SettingsPillButtonStyle(height: 28))
            .accessibilityLabel("Forget \(record.name)")
        }
        .padding(.horizontal, SettingsStyle.rowInset)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
        .accessibilityElement(children: .contain)
    }
}
