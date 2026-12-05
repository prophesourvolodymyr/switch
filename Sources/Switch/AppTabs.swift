import AppKit
import ApplicationServices
import Foundation

struct AppTab: Identifiable, Hashable {
    let id: String
    let title: String
    let detail: String?
    let isSelected: Bool
    var key: String?

    var stableKey: String { key ?? id }
}

enum AppTabs {
    private static let browserBundleIDs: Set<String> = [
        "com.apple.Safari",
        "com.google.Chrome",
        "company.thebrowser.Browser",
        "com.brave.Browser",
        "com.microsoft.edgemac",
        "com.vivaldi.Vivaldi",
    ]
    private static let messagingTimeout: Float = 1.0
    private static let processTimeout: TimeInterval = 2.5

    static func supports(bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return !browserBundleIDs.contains(bundleID)
    }

    static func tabs(pid: pid_t, bundleID: String?, windowID: CGWindowID, windowTitle: String) -> [AppTab] {
        guard let bundleID, supports(bundleID: bundleID) else { return [] }
        let found: [AppTab]
        switch route(for: bundleID) {
        case .script(let app):
            found = ScriptTabs.list(app, windowID: windowID, windowTitle: windowTitle)
        case .wezterm:
            found = WezTermTabs.list(windowTitle: windowTitle)
        case .kitty:
            found = KittyTabs.list(pid: pid, windowID: windowID, windowTitle: windowTitle)
        case .accessibility:
            found = AccessibilityTabs.list(pid: pid, windowID: windowID)
        }
        return found.count >= 2 ? found : []
    }

    static func select(_ tab: AppTab, pid: pid_t, bundleID: String?, windowID: CGWindowID) -> Bool {
        guard let bundleID, supports(bundleID: bundleID) else { return false }
        switch route(for: bundleID) {
        case .script(let app):
            guard let title = AccessibilityTabs.windowTitle(pid: pid, windowID: windowID) else { return false }
            return ScriptTabs.select(app, tab: tab, windowID: windowID, windowTitle: title)
        case .wezterm:
            return WezTermTabs.select(tab)
        case .kitty:
            return KittyTabs.select(tab, pid: pid)
        case .accessibility:
            for attempt in 0..<5 {
                if attempt > 0 { Thread.sleep(forTimeInterval: 0.12) }
                if AccessibilityTabs.select(tab, pid: pid, windowID: windowID) { return true }
            }
            return false
        }
    }

    private enum Route {
        case script(ScriptApp)
        case wezterm
        case kitty
        case accessibility
    }

    private static func route(for bundleID: String) -> Route {
        switch bundleID {
        case "com.apple.Terminal": return .script(.terminal)
        case "com.googlecode.iterm2": return .script(.iTerm2)
        case "com.mitchellh.ghostty": return ghosttyHasTabScripting() ? .script(.ghostty) : .accessibility
        case "com.github.wez.wezterm": return .wezterm
        case "net.kovidgoyal.kitty": return .kitty
        default: return .accessibility
        }
    }

    private static func ghosttyHasTabScripting() -> Bool {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.mitchellh.ghostty"),
              let version = Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        else { return false }
        return isVersion(version, atLeast: [1, 3])
    }

    private static func isVersion(_ version: String, atLeast minimum: [Int]) -> Bool {
        let parts = version.split(separator: ".").map { Int($0) ?? 0 }
        for (index, required) in minimum.enumerated() {
            let actual = index < parts.count ? parts[index] : 0
            if actual != required { return actual > required }
        }
        return true
    }

    private static func automationGranted(bundleID: String) -> Bool {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        return AEDeterminePermissionToAutomateTarget(target.aeDesc, AEEventClass(typeWildCard), AEEventID(typeWildCard), false) == noErr
    }

    private static func literal(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func parseID(_ id: String) -> (index: Int, label: String)? {
        let parts = id.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, let index = Int(parts[0]) else { return nil }
        return (index, String(parts[1]))
    }

    private static func firstExecutable(_ paths: [String]) -> String? {
        paths.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private static func run(_ executable: String, _ arguments: [String]) -> Data? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        let watchdog = DispatchWorkItem {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + processTimeout, execute: watchdog)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        watchdog.cancel()
        return process.terminationStatus == 0 ? data : nil
    }

    private enum ScriptApp {
        case terminal, iTerm2, ghostty

        var bundleID: String {
            switch self {
            case .terminal: return "com.apple.Terminal"
            case .iTerm2: return "com.googlecode.iterm2"
            case .ghostty: return "com.mitchellh.ghostty"
            }
        }

        var labelLines: [String] {
            let specific: [String]
            switch self {
            case .terminal:
                specific = [
                    "set lbl to \"\"",
                    "try",
                    "set lbl to custom title of t",
                    "end try",
                    "if lbl is \"\" then",
                    "try",
                    "set lbl to item -1 of (processes of t)",
                    "end try",
                    "end if",
                ]
            case .iTerm2:
                specific = ["set lbl to name of current session of t"]
            case .ghostty:
                specific = ["set lbl to name of t"]
            }
            return specific + ["if lbl is \"\" then set lbl to \"Tab \" & i"]
        }

        var selectedExpression: String {
            switch self {
            case .terminal, .ghostty: return "selected of t"
            case .iTerm2: return "t is current tab of w"
            }
        }

        var detailExpression: String {
            switch self {
            case .terminal: return "tty of t"
            case .iTerm2, .ghostty: return "\"\""
            }
        }

        var selectLine: String {
            switch self {
            case .terminal: return "set selected of tab hit of w to true"
            case .iTerm2: return "set current tab of w to (tab hit of w)"
            case .ghostty: return "select tab (tab hit of w)"
            }
        }
    }

    private enum ScriptTabs {
        static func list(_ app: ScriptApp, windowID: CGWindowID, windowTitle: String) -> [AppTab] {
            guard AppTabs.automationGranted(bundleID: app.bundleID) else { return [] }
            let source = wrap(app, windowID: windowID, windowTitle: windowTitle, body: listBody(app))
            guard let data = AppTabs.run("/usr/bin/osascript", ["-e", source]) else { return [] }
            let tabs = parse(String(decoding: data, as: UTF8.self))
            guard app == .terminal else { return tabs }
            return tabs.map { tab in
                var keyed = tab
                keyed.key = tab.detail.map { "tty:\($0)" }
                return keyed
            }
        }

        static func select(_ app: ScriptApp, tab: AppTab, windowID: CGWindowID, windowTitle: String) -> Bool {
            guard AppTabs.automationGranted(bundleID: app.bundleID), let expected = AppTabs.parseID(tab.id) else { return false }
            let source = wrap(app, windowID: windowID, windowTitle: windowTitle, body: selectBody(app, expected: expected))
            guard let data = AppTabs.run("/usr/bin/osascript", ["-e", source]) else { return false }
            return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == "ok"
        }

        private static func parse(_ output: String) -> [AppTab] {
            output.split(separator: "\n").compactMap { line -> AppTab? in
                let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                guard fields.count == 4, let index = Int(fields[0]) else { return nil }
                return AppTab(
                    id: "\(index)|\(fields[2])",
                    title: fields[2],
                    detail: fields[3].isEmpty ? nil : fields[3],
                    isSelected: fields[1] == "true"
                )
            }
        }

        private static func wrap(_ app: ScriptApp, windowID: CGWindowID, windowTitle: String, body: [String]) -> String {
            let head = [
                "tell application id \"\(app.bundleID)\"",
                "repeat with w in windows",
                "if (id of w as text) is \"\(windowID)\" or (name of w) is \"\(AppTabs.literal(windowTitle))\" then",
            ]
            let tail = ["end if", "end repeat", "end tell", "return \"\""]
            return (head + body + tail).joined(separator: "\n")
        }

        private static func listBody(_ app: ScriptApp) -> [String] {
            [
                "set tb to ASCII character 9",
                "set nl to ASCII character 10",
                "set out to \"\"",
                "set i to 0",
                "repeat with t in tabs of w",
                "set i to i + 1",
            ] + app.labelLines + [
                "set out to out & i & tb & (\(app.selectedExpression)) & tb & lbl & tb & (\(app.detailExpression)) & nl",
                "end repeat",
                "return out",
            ]
        }

        private static func selectBody(_ app: ScriptApp, expected: (index: Int, label: String)) -> [String] {
            [
                "set i to 0",
                "set hit to 0",
                "repeat with t in tabs of w",
                "set i to i + 1",
            ] + app.labelLines + [
                "if lbl is \"\(AppTabs.literal(expected.label))\" then",
                "if i is \(expected.index) then",
                "set hit to i",
                "exit repeat",
                "end if",
                "if hit is 0 then set hit to i",
                "end if",
                "end repeat",
                "if hit is 0 then return \"\"",
                app.selectLine,
                "return \"ok\"",
            ]
        }
    }

    private enum WezTermTabs {
        private static let candidates = [
            "/Applications/WezTerm.app/Contents/MacOS/wezterm",
            "/opt/homebrew/bin/wezterm",
            "/usr/local/bin/wezterm",
        ]

        static func list(windowTitle: String) -> [AppTab] {
            guard let cli = AppTabs.firstExecutable(candidates), let panes = panes(cli) else { return [] }
            guard let windowID = panes.first(where: { ($0["window_title"] as? String) == windowTitle })?["window_id"] as? Int else {
                return []
            }
            return tabs(in: panes.filter { ($0["window_id"] as? Int) == windowID }, windowTitle: windowTitle)
        }

        static func select(_ tab: AppTab) -> Bool {
            guard let cli = AppTabs.firstExecutable(candidates) else { return false }
            return AppTabs.run(cli, ["cli", "activate-tab", "--tab-id", tab.id]) != nil
        }

        private static func panes(_ cli: String) -> [[String: Any]]? {
            guard let data = AppTabs.run(cli, ["cli", "list", "--format", "json"]) else { return nil }
            return (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]]
        }

        private static func tabs(in panes: [[String: Any]], windowTitle: String) -> [AppTab] {
            var seen = Set<Int>()
            var result: [AppTab] = []
            for pane in panes {
                guard let tabID = pane["tab_id"] as? Int, seen.insert(tabID).inserted else { continue }
                let title = pane["tab_title"] as? String ?? ""
                result.append(AppTab(
                    id: "\(tabID)",
                    title: title.isEmpty ? "Tab \(result.count + 1)" : title,
                    detail: nil,
                    isSelected: title == windowTitle
                ))
            }
            return result
        }
    }

    private enum KittyTabs {
        private static let candidates = [
            "/Applications/kitty.app/Contents/MacOS/kitten",
            "/opt/homebrew/bin/kitten",
            "/usr/local/bin/kitten",
        ]

        static func list(pid: pid_t, windowID: CGWindowID, windowTitle: String) -> [AppTab] {
            guard let kitten = AppTabs.firstExecutable(candidates),
                  let address = listenAddress(pid: pid),
                  let osWindows = osWindows(kitten, address: address),
                  let osWindow = matchingOSWindow(osWindows, windowID: windowID, windowTitle: windowTitle),
                  let tabs = osWindow["tabs"] as? [[String: Any]]
            else { return [] }
            return tabs.enumerated().compactMap { index, tab -> AppTab? in
                guard let tabID = tab["id"] as? Int else { return nil }
                let title = tab["title"] as? String ?? ""
                return AppTab(
                    id: "\(tabID)",
                    title: title.isEmpty ? "Tab \(index + 1)" : title,
                    detail: nil,
                    isSelected: (tab["is_active"] as? Bool) ?? false
                )
            }
        }

        static func select(_ tab: AppTab, pid: pid_t) -> Bool {
            guard let kitten = AppTabs.firstExecutable(candidates), let address = listenAddress(pid: pid) else { return false }
            return AppTabs.run(kitten, ["@", "--to", address, "focus-tab", "--match", "id:\(tab.id)"]) != nil
        }

        private static func osWindows(_ kitten: String, address: String) -> [[String: Any]]? {
            guard let data = AppTabs.run(kitten, ["@", "--to", address, "ls"]) else { return nil }
            return (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]]
        }

        private static func matchingOSWindow(_ windows: [[String: Any]], windowID: CGWindowID, windowTitle: String) -> [String: Any]? {
            if let exact = windows.first(where: { ($0["platform_window_id"] as? Int) == Int(windowID) }) {
                return exact
            }
            guard !windowTitle.isEmpty else { return nil }
            let byTitle = windows.filter { window in
                (window["tabs"] as? [[String: Any]] ?? []).contains { ($0["title"] as? String) == windowTitle }
            }
            return byTitle.count == 1 ? byTitle[0] : nil
        }

        private static func listenAddress(pid: pid_t) -> String? {
            for path in configPaths() {
                guard let text = try? String(contentsOfFile: path, encoding: .utf8),
                      let value = listenValue(in: text)
                else { continue }
                return value.replacingOccurrences(of: "{kitty_pid}", with: "\(pid)")
            }
            return nil
        }

        private static func listenValue(in text: String) -> String? {
            for line in text.split(whereSeparator: \.isNewline) {
                let parts = line.split(maxSplits: 1, whereSeparator: \.isWhitespace)
                if parts.count == 2, parts[0] == "listen_on" {
                    return String(parts[1]).trimmingCharacters(in: .whitespaces)
                }
            }
            return nil
        }

        private static func configPaths() -> [String] {
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            let config = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"] ?? home + "/.config"
            return [config + "/kitty/kitty.conf", home + "/Library/Preferences/kitty/kitty.conf"]
        }
    }

    private enum AccessibilityTabs {
        static func list(pid: pid_t, windowID: CGWindowID) -> [AppTab] {
            guard let window = window(pid: pid, windowID: windowID) else { return [] }
            return tabButtons(in: window).enumerated().map { index, button in
                let name = label(of: button, index: index)
                return AppTab(id: "\(index)|\(name)", title: name, detail: nil, isSelected: isSelected(button), key: "ax:\(CFHash(button))")
            }
        }

        static func select(_ tab: AppTab, pid: pid_t, windowID: CGWindowID) -> Bool {
            guard let window = window(pid: pid, windowID: windowID),
                  let expected = AppTabs.parseID(tab.id),
                  let button = match(tabButtons(in: window), expected: expected)
            else { return false }
            return AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
        }

        static func windowTitle(pid: pid_t, windowID: CGWindowID) -> String? {
            guard let window = window(pid: pid, windowID: windowID) else { return nil }
            return attribute(window, kAXTitleAttribute as String) as? String
        }

        private static func window(pid: pid_t, windowID: CGWindowID) -> AXUIElement? {
            AXHelpers.element(pid: pid, wid: windowID)
        }

        private static func tabButtons(in window: AXUIElement) -> [AXUIElement] {
            guard let group = tabGroup(in: window, depth: 4) else { return [] }
            return elements(group, kAXChildrenAttribute as String).filter { role($0) == kAXRadioButtonRole as String }
        }

        private static func tabGroup(in element: AXUIElement, depth: Int) -> AXUIElement? {
            var level = [element]
            for _ in 0...depth {
                if let group = level.first(where: { role($0) == kAXTabGroupRole as String }) { return group }
                level = level.flatMap { elements($0, kAXChildrenAttribute as String) }
                if level.isEmpty { return nil }
            }
            return nil
        }

        private static func match(_ buttons: [AXUIElement], expected: (index: Int, label: String)) -> AXUIElement? {
            if buttons.indices.contains(expected.index),
               label(of: buttons[expected.index], index: expected.index) == expected.label {
                return buttons[expected.index]
            }
            return buttons.indices.first { label(of: buttons[$0], index: $0) == expected.label }.map { buttons[$0] }
        }

        private static func label(of button: AXUIElement, index: Int) -> String {
            let title = attribute(button, kAXTitleAttribute as String) as? String ?? ""
            return title.isEmpty ? "Tab \(index + 1)" : title
        }

        private static func isSelected(_ button: AXUIElement) -> Bool {
            (attribute(button, kAXValueAttribute as String) as? NSNumber)?.intValue == 1
        }

        private static func role(_ element: AXUIElement) -> String? {
            attribute(element, kAXRoleAttribute as String) as? String
        }

        private static func cgWindowID(_ element: AXUIElement) -> CGWindowID? {
            var id: CGWindowID = 0
            return _AXUIElementGetWindow(element, &id) == .success ? id : nil
        }

        private static func elements(_ element: AXUIElement, _ name: String) -> [AXUIElement] {
            attribute(element, name) as? [AXUIElement] ?? []
        }

        private static func attribute(_ element: AXUIElement, _ name: String) -> AnyObject? {
            AXUIElementSetMessagingTimeout(element, AppTabs.messagingTimeout)
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
            return value as AnyObject?
        }
    }
}
