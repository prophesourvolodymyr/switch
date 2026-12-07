import AppKit

enum ProjectScanner {
    typealias Observation = (bundleID: String, appName: String, projects: [DetectedProject])

    nonisolated static func scanIfEnabled() -> [Observation]? {
        guard UserDefaults.standard.read(SwitchPreferences.rememberProjectsKey, default: true) else { return nil }
        return scan()
    }

    nonisolated static func scan() -> [Observation] {
        var result: [Observation] = []
        for bundleID in TerminalProjects.bundleIDs.sorted() {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) {
                let projects = TerminalProjects.scan(appPID: app.processIdentifier)
                if !projects.isEmpty { result.append((bundleID, app.localizedName ?? bundleID, projects)) }
            }
        }
        for bundleID in EditorProjects.bundleIDs.sorted() {
            guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { continue }
            let projects = EditorProjects.openProjects(bundleID: bundleID)
            if !projects.isEmpty { result.append((bundleID, app.localizedName ?? bundleID, projects)) }
        }
        return result
    }
}
