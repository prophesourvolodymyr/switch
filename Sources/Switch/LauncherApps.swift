import AppKit

struct LauncherApp: Identifiable, Equatable {
    let bundleID: String
    let url: URL
    let name: String
    let icon: NSImage

    var id: String { bundleID }

    static func == (lhs: LauncherApp, rhs: LauncherApp) -> Bool {
        lhs.bundleID == rhs.bundleID && lhs.url == rhs.url
    }
}

@MainActor
enum LauncherCatalog {
    private static var cache: [String: LauncherApp] = [:]
    private static var installed: [LauncherApp]?

    static func app(bundleID: String) -> LauncherApp? {
        if let hit = cache[bundleID] { return hit }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let app = makeApp(bundleID: bundleID, url: url)
        cache[bundleID] = app
        return app
    }

    static func apps(for bundleIDs: [String]) -> [LauncherApp] {
        bundleIDs.compactMap(app(bundleID:))
    }

    static func launch(_ app: LauncherApp) {
        NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
    }

    static func installedApps() async -> [LauncherApp] {
        if let installed { return installed }
        let found = await Task.detached(priority: .userInitiated) { scanInstalled() }.value
        let apps = found.map { entry -> LauncherApp in
            if let hit = cache[entry.bundleID] { return hit }
            let app = makeApp(bundleID: entry.bundleID, url: entry.url)
            cache[entry.bundleID] = app
            return app
        }
        installed = apps
        return apps
    }

    static func runningApps() -> [LauncherApp] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { $0.bundleIdentifier }
            .compactMap(app(bundleID:))
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func invalidate() {
        cache.removeAll()
        installed = nil
    }

    private static func makeApp(bundleID: String, url: URL) -> LauncherApp {
        let name = FileManager.default.displayName(atPath: url.path)
            .replacingOccurrences(of: ".app", with: "")
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = NSSize(width: 128, height: 128)
        return LauncherApp(bundleID: bundleID, url: url, name: name, icon: icon)
    }

    private nonisolated static func scanInstalled() -> [(bundleID: String, url: URL)] {
        let roots = [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/System/Applications"),
            URL(fileURLWithPath: "/System/Applications/Utilities"),
            URL(fileURLWithPath: "/Applications/Utilities"),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
        ]
        var seen = Set<String>()
        var result: [(bundleID: String, url: URL)] = []
        for root in roots {
            let entries = (try? FileManager.default.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )) ?? []
            for url in entries where url.pathExtension == "app" {
                guard let bundleID = Bundle(url: url)?.bundleIdentifier, seen.insert(bundleID).inserted else { continue }
                result.append((bundleID, url))
            }
        }
        return result.sorted {
            $0.url.deletingPathExtension().lastPathComponent
                .localizedCaseInsensitiveCompare($1.url.deletingPathExtension().lastPathComponent) == .orderedAscending
        }
    }
}
