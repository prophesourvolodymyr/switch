import AppKit

@MainActor
enum LauncherCapture {
    static func draft(for window: WindowInfo, browserTabs: [BrowserTab]) -> SavedWindowDraft {
        let bundleID = window.bundleID ?? ""
        if BrowserTabs.handles(bundleID: window.bundleID),
           let tab = BrowserWindowMatcher.activeTabs(windows: [window], tabs: browserTabs)[window.id] {
            return draft(for: tab)
        }
        if TerminalProjects.isTerminal(bundleID: window.bundleID) {
            let projects = TerminalProjects.scan(appPID: window.pid)
            let match = TerminalProjects.bestMatch(title: window.title, among: projects)
            return SavedWindowDraft(
                kind: .project,
                bundleID: bundleID,
                appName: window.appName,
                title: match?.name ?? window.title,
                path: match?.root,
                matchText: match?.name
            )
        }
        if EditorProjects.supports(bundleID: window.bundleID),
           let name = EditorProjects.projectName(fromTitle: window.title, bundleID: bundleID) {
            return SavedWindowDraft(
                kind: .project,
                bundleID: bundleID,
                appName: window.appName,
                title: name,
                path: EditorProjects.resolve(name: name, bundleID: bundleID),
                matchText: name
            )
        }
        return draft(forApp: bundleID, name: window.appName)
    }

    static func draft(for tab: BrowserTab) -> SavedWindowDraft {
        let path = SiteURL.parts(tab.url)?.path ?? ""
        return SavedWindowDraft(
            kind: .website,
            bundleID: tab.bundleID,
            appName: tab.browserName,
            title: tab.title,
            url: tab.url,
            siteMatch: path.isEmpty ? .host : .page
        )
    }

    static func draft(for tab: PickerTab, browserTabs: [BrowserTab]) -> SavedWindowDraft {
        switch tab.source {
        case .browser(let browserTab): return draft(for: browserTab)
        case .app(_, let window): return draft(for: window, browserTabs: browserTabs)
        }
    }

    static func draft(for app: LauncherApp) -> SavedWindowDraft {
        draft(forApp: app.bundleID, name: app.name)
    }

    static func draft(forApp bundleID: String, name: String) -> SavedWindowDraft {
        SavedWindowDraft(kind: .app, bundleID: bundleID, appName: name, title: name)
    }
}
