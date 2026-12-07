import AppKit

private enum OSA {
    static func run(_ source: String, timeout: TimeInterval = 4) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return false
        }
        let watchdog = DispatchWorkItem {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: watchdog)
        process.waitUntilExit()
        watchdog.cancel()
        return process.terminationStatus == 0
    }

    static func literal(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
}

@MainActor
enum GhosttyWindows {
    static let bundleID = "com.mitchellh.ghostty"

    static func open(folder: URL, appURL: URL) {
        guard NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first != nil else {
            plainOpen(folder, appURL: appURL, completion: nil)
            return
        }
        guard AppTabs.ghosttyHasTabScripting() else {
            tabThenWindow(folder, appURL: appURL)
            return
        }
        let source = newWindowScript(path: folder.path)
        DispatchQueue.global(qos: .userInitiated).async {
            if !OSA.run(source) {
                DispatchQueue.main.async { MainActor.assumeIsolated { tabThenWindow(folder, appURL: appURL) } }
            }
        }
    }

    nonisolated static func newWindowScript(path: String) -> String {
        """
        tell application "Ghostty"
            set cfg to new surface configuration
            set initial working directory of cfg to "\(OSA.literal(path))"
            set win to new window with configuration cfg
            activate window win
        end tell
        """
    }

    private static func plainOpen(_ folder: URL, appURL: URL, completion: ((NSRunningApplication?, Error?) -> Void)?) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open([folder], withApplicationAt: appURL, configuration: config, completionHandler: completion)
    }

    private struct FocusedState {
        let windowID: CGWindowID
        let tabs: Int
    }

    private static func focusedState(pid: pid_t) -> FocusedState? {
        let app = AXHelpers.appElement(for: pid)
        guard let ref = AXHelpers.attribute(kAXFocusedWindowAttribute, of: app) else { return nil }
        let window = ref as! AXUIElement
        guard let id = AXHelpers.windowID(of: window) else { return nil }
        let tabs = AppTabs.tabs(pid: pid, bundleID: bundleID, windowID: id, windowTitle: AXHelpers.title(of: window)).count
        return FocusedState(windowID: id, tabs: max(tabs, 1))
    }

    private static func tabThenWindow(_ folder: URL, appURL: URL) {
        guard let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
            plainOpen(folder, appURL: appURL, completion: nil)
            return
        }
        let pid = running.processIdentifier
        let before = focusedState(pid: pid)
        plainOpen(folder, appURL: appURL) { _, error in
            guard error == nil, let before else { return }
            Task { @MainActor in await moveNewTab(pid: pid, before: before) }
        }
    }

    private static func moveNewTab(pid: pid_t, before: FocusedState) async {
        for _ in 0..<16 {
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard let now = focusedState(pid: pid) else { continue }
            if now.windowID != before.windowID && now.tabs == 1 { return }
            if now.tabs > before.tabs {
                if pressMenuItem(titled: "Move Tab to New Window", pid: pid) { return }
            }
        }
    }

    private static func pressMenuItem(titled title: String, pid: pid_t) -> Bool {
        let app = AXHelpers.appElement(for: pid)
        guard let bar = AXHelpers.attribute(kAXMenuBarAttribute, of: app) else { return false }
        for top in AXHelpers.children(of: bar as! AXUIElement) where AXHelpers.title(of: top) == "Window" {
            for menu in AXHelpers.children(of: top) {
                for item in AXHelpers.children(of: menu) where AXHelpers.title(of: item) == title {
                    guard AXHelpers.attribute(kAXEnabledAttribute, of: item) as? Bool == true else { return false }
                    return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
                }
            }
        }
        return false
    }
}

@MainActor
enum ProjectOpener {
    static func open(path: String, bundleID: String) {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            NSSound.beep()
            return
        }
        let target = URL(fileURLWithPath: path)
        if bundleID == GhosttyWindows.bundleID {
            GhosttyWindows.open(folder: target, appURL: appURL)
            return
        }
        if let arguments = newInstanceArguments(bundleID: bundleID, path: path) {
            let config = NSWorkspace.OpenConfiguration()
            config.createsNewApplicationInstance = true
            config.arguments = arguments
            config.activates = true
            NSWorkspace.shared.openApplication(at: appURL, configuration: config, completionHandler: nil)
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open([target], withApplicationAt: appURL, configuration: config, completionHandler: nil)
    }

    nonisolated static func newInstanceArguments(bundleID: String, path: String) -> [String]? {
        switch bundleID {
        case "org.alacritty": ["--working-directory", path]
        case "net.kovidgoyal.kitty": ["--directory", path]
        case "com.github.wez.wezterm": ["start", "--cwd", path]
        default: nil
        }
    }
}

@MainActor
enum LauncherOpener {
    static func perform(_ hit: LauncherHit, bringHere: Bool = true, verifyTabs: Bool = false, windows: [WindowInfo] = []) {
        if verifyTabs, case .open(let saved) = hit.action, verifyThenOpen(saved, windows: windows) {
            SavedWindowStore.shared.recordUse(saved.id)
            return
        }
        perform(hit.action, bringHere: bringHere)
        SavedWindowStore.shared.recordUse(hit.saved.id)
    }

    private static func verifyThenOpen(_ saved: SavedWindow, windows: [WindowInfo]) -> Bool {
        switch saved.kind {
        case .website:
            guard BrowserTabs.runningBundleIDs().contains(saved.bundleID) else { return false }
            let rank = TabRecency.shared.rank
            DispatchQueue.global(qos: .userInitiated).async {
                let tabs = BrowserTabs.snapshot(running: [saved.bundleID])
                if let live = LauncherResolver.liveTab(for: saved, in: tabs, rank: rank) {
                    _ = BrowserTabs.activate(live)
                } else {
                    DispatchQueue.main.async { MainActor.assumeIsolated { open(saved) } }
                }
            }
            return true
        case .project:
            guard let needle = LauncherResolver.needle(for: saved), AppTabs.supports(bundleID: saved.bundleID) else { return false }
            let candidates = windows.filter { $0.bundleID == saved.bundleID && !$0.isWindowless }
            guard !candidates.isEmpty else { return false }
            DispatchQueue.global(qos: .userInitiated).async {
                var found: (tab: AppTab, window: WindowInfo)?
                for window in candidates {
                    let tabs = AppTabs.tabs(pid: window.pid, bundleID: window.bundleID, windowID: window.id, windowTitle: window.title)
                    if let tab = tabs.first(where: { LauncherResolver.titleContains($0.title, needle) }) {
                        found = (tab, window)
                        break
                    }
                }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        if let found { SwitchModel.focusAppTab(found.tab, in: found.window) } else { open(saved) }
                    }
                }
            }
            return true
        case .app:
            return false
        }
    }

    static func perform(_ action: LauncherAction, bringHere: Bool = true) {
        switch action {
        case .focusWindow(let window):
            WindowFocuser.focus(window, bringHere: bringHere)
        case .focusAppTab(let tab, let window):
            SwitchModel.focusAppTab(tab, in: window)
        case .focusTab(let tab):
            DispatchQueue.global(qos: .userInitiated).async { _ = BrowserTabs.activate(tab) }
        case .open(let saved):
            open(saved)
        }
    }

    static func open(_ saved: SavedWindow) {
        switch saved.kind {
        case .app:
            launchApp(bundleID: saved.bundleID)
        case .website:
            guard let raw = saved.url, let url = URL(string: raw) else {
                launchApp(bundleID: saved.bundleID)
                return
            }
            guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: saved.bundleID) else {
                NSWorkspace.shared.open(url)
                return
            }
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: config, completionHandler: nil)
        case .project:
            guard let path = saved.path, FileManager.default.fileExists(atPath: path) else {
                launchApp(bundleID: saved.bundleID)
                return
            }
            ProjectOpener.open(path: path, bundleID: saved.bundleID)
        }
    }

    static func open(_ record: ProjectRecord) {
        guard FileManager.default.fileExists(atPath: record.path) else {
            NSSound.beep()
            return
        }
        ProjectOpener.open(path: record.path, bundleID: record.bundleID)
    }

    private static func launchApp(bundleID: String) {
        guard let app = LauncherCatalog.app(bundleID: bundleID) else {
            NSSound.beep()
            return
        }
        LauncherCatalog.launch(app)
    }
}
