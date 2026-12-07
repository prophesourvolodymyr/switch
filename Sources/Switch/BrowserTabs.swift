import AppKit

struct BrowserTab: Identifiable, Hashable {
    let id: String
    let browserName: String
    let bundleID: String
    let windowIndex: Int
    let tabIndex: Int
    let title: String
    let url: String
    var key = ""
    var isActive = false
    var windowName = ""
    var windowBounds: CGRect?
    var isPinned = false

    var searchText: String { "\(browserName) \(title) \(url)".lowercased() }
    var stableKey: String { key.isEmpty ? id : key }

    var host: String? {
        URL(string: url)?.host?.replacingOccurrences(of: "www.", with: "")
    }
}

enum BrowserTabs {
    private enum Kind {
        case safari
        case chromium
        case activeTab(SelectStyle)
    }

    private enum SelectStyle {
        case focusCommand
        case tabSelect

        var pinnedList: String {
            switch self {
            case .focusCommand: "isPinned of tabs of winRef"
            case .tabSelect: "location of tabs of winRef"
            }
        }

        var pinnedTest: String {
            switch self {
            case .focusCommand: "item t of pinList"
            case .tabSelect: "((item t of pinList) as text) is not \"unpinned\""
            }
        }
    }

    private struct Browser {
        let name: String
        let bundleID: String
        let processName: String
        let kind: Kind

        var listScript: String {
            switch kind {
            case .safari: BrowserTabs.safariScript
            case .chromium: BrowserTabs.chromiumScript(name: processName)
            case .activeTab(let style): BrowserTabs.activeTabScript(name: processName, style: style)
            }
        }

        func activateScript(window: Int, tab: Int) -> String {
            switch kind {
            case .safari:
                """
                tell application "\(processName)"
                    activate
                    set current tab of window \(window) to tab \(tab) of window \(window)
                    set index of window \(window) to 1
                end tell
                """
            case .chromium:
                """
                tell application "\(processName)"
                    activate
                    set active tab index of window \(window) to \(tab)
                    set index of window \(window) to 1
                end tell
                """
            case .activeTab(.focusCommand):
                """
                tell application "\(processName)"
                    activate
                    focus tab \(tab) of window \(window)
                end tell
                """
            case .activeTab(.tabSelect):
                """
                tell application "\(processName)"
                    activate
                    tell window \(window)
                        tell tab \(tab)
                            select
                        end tell
                    end tell
                end tell
                """
            }
        }
    }

    private static let browsers = [
        Browser(name: "Safari", bundleID: "com.apple.Safari", processName: "Safari", kind: .safari),
        Browser(name: "Google Chrome", bundleID: "com.google.Chrome", processName: "Google Chrome", kind: .chromium),
        Browser(name: "Arc", bundleID: "company.thebrowser.Browser", processName: "Arc", kind: .activeTab(.tabSelect)),
        Browser(name: "Dia", bundleID: "company.thebrowser.dia", processName: "Dia", kind: .activeTab(.focusCommand)),
        Browser(name: "Brave Browser", bundleID: "com.brave.Browser", processName: "Brave Browser", kind: .chromium),
        Browser(name: "Microsoft Edge", bundleID: "com.microsoft.edgemac", processName: "Microsoft Edge", kind: .chromium),
        Browser(name: "Vivaldi", bundleID: "com.vivaldi.Vivaldi", processName: "Vivaldi", kind: .chromium)
    ]

    static func handles(bundleID: String?) -> Bool {
        browsers.contains { $0.bundleID == bundleID }
    }

    static func runningBundleIDs() -> Set<String> {
        Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    }

    static func snapshot(running: Set<String>) -> [BrowserTab] {
        browsers.flatMap { browser in
            guard running.contains(browser.bundleID) else { return [BrowserTab]() }
            return (run(script: browser.listScript) ?? []).compactMap { parse($0, name: browser.name, bundleID: browser.bundleID) }
        }
    }

    static func parse(_ line: String, name: String, bundleID: String) -> BrowserTab? {
        let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard fields.count >= 4,
              let windowIndex = Int(fields[0]),
              let tabIndex = Int(fields[1]) else { return nil }
        let title = fields[2].isEmpty ? (fields[3].isEmpty ? "Untitled" : fields[3]) : fields[2]
        var tab = BrowserTab(
            id: "\(bundleID):\(windowIndex):\(tabIndex)",
            browserName: name,
            bundleID: bundleID,
            windowIndex: windowIndex,
            tabIndex: tabIndex,
            title: title,
            url: fields[3]
        )
        if fields.count > 4 { tab.key = fields[4] }
        if fields.count > 5 { tab.isActive = fields[5] == "true" }
        if fields.count > 6 { tab.windowName = fields[6] }
        if fields.count > 7 { tab.windowBounds = bounds(from: fields[7]) }
        if fields.count > 8 { tab.isPinned = fields[8] == "true" }
        return tab
    }

    static func bounds(from text: String) -> CGRect? {
        let parts = text.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard parts.count == 4, parts[2] > parts[0], parts[3] > parts[1] else { return nil }
        return CGRect(x: parts[0], y: parts[1], width: parts[2] - parts[0], height: parts[3] - parts[1])
    }

    private static let lock = NSLock()
    private static var inFlight = false
    private static var latest: (@MainActor ([BrowserTab]) -> Void)?

    /// Off the main thread. One sweep at a time; the newest caller gets the result.
    static func refresh(_ completion: @escaping @MainActor ([BrowserTab]) -> Void) {
        lock.lock()
        latest = completion
        if inFlight { lock.unlock(); return }
        inFlight = true
        lock.unlock()
        let running = runningBundleIDs()
        DispatchQueue.global(qos: .userInitiated).async {
            let tabs = snapshot(running: running)
            lock.lock()
            let handler = latest
            latest = nil
            inFlight = false
            lock.unlock()
            if let handler { Task { @MainActor in handler(tabs) } }
        }
    }

    @discardableResult
    static func activate(_ tab: BrowserTab) -> Bool {
        guard let browser = browsers.first(where: { $0.bundleID == tab.bundleID }) else { return false }
        return run(script: browser.activateScript(window: tab.windowIndex, tab: tab.tabIndex)) != nil
    }

    static let safariScript = """
    set tb to ASCII character 9
    set nl to ASCII character 10
    set output to ""
    tell application "Safari"
        repeat with w from 1 to (count of windows)
            set winRef to window w
            set winName to ""
            try
                set winName to (name of winRef) as text
            end try
            set winID to ""
            try
                set winID to (id of winRef) as text
            end try
            set b to {0, 0, 0, 0}
            try
                set b to bounds of winRef
            end try
            set activeIndex to 0
            try
                set activeIndex to index of current tab of winRef
            end try
            set titleList to {}
            set urlList to {}
            try
                set titleList to name of tabs of winRef
            end try
            try
                set urlList to URL of tabs of winRef
            end try
            set boundsText to "" & (item 1 of b) & "," & (item 2 of b) & "," & (item 3 of b) & "," & (item 4 of b)
            repeat with t from 1 to (count of titleList)
                set ttl to ""
                try
                    set ttl to (item t of titleList) as text
                end try
                set u to ""
                try
                    set u to (item t of urlList) as text
                end try
                set output to output & w & tb & t & tb & ttl & tb & u & tb & winID & "|" & u & tb & ((activeIndex is t) as text) & tb & winName & tb & boundsText & nl
            end repeat
        end repeat
    end tell
    return output
    """

    static func chromiumScript(name: String) -> String {
        """
        set tb to ASCII character 9
        set nl to ASCII character 10
        set output to ""
        tell application "\(name)"
            repeat with w from 1 to (count of windows)
                set winRef to window w
                set winName to ""
                try
                    set winName to (name of winRef) as text
                end try
                set b to {0, 0, 0, 0}
                try
                    set b to bounds of winRef
                end try
                set activeIndex to 0
                try
                    set activeIndex to active tab index of winRef
                end try
                set titleList to {}
                set urlList to {}
                set keyList to {}
                try
                    set titleList to title of tabs of winRef
                end try
                try
                    set urlList to URL of tabs of winRef
                end try
                try
                    set keyList to id of tabs of winRef
                end try
                set boundsText to "" & (item 1 of b) & "," & (item 2 of b) & "," & (item 3 of b) & "," & (item 4 of b)
                repeat with t from 1 to (count of titleList)
                    set ttl to ""
                    try
                        set ttl to (item t of titleList) as text
                    end try
                    set u to ""
                    try
                        set u to (item t of urlList) as text
                    end try
                    set k to ""
                    try
                        set k to (item t of keyList) as text
                    end try
                    set output to output & w & tb & t & tb & ttl & tb & u & tb & k & tb & ((activeIndex is t) as text) & tb & winName & tb & boundsText & nl
                end repeat
            end repeat
        end tell
        return output
        """
    }

    private static func activeTabScript(name: String, style: SelectStyle) -> String {
        """
        set tb to ASCII character 9
        set nl to ASCII character 10
        set output to ""
        tell application "\(name)"
            repeat with w from 1 to (count of windows)
                set winRef to window w
                set winName to ""
                try
                    set winName to (name of winRef) as text
                end try
                set activeKey to ""
                try
                    set activeKey to (id of active tab of winRef) as text
                end try
                set titleList to {}
                set urlList to {}
                set keyList to {}
                set pinList to {}
                try
                    set titleList to title of tabs of winRef
                end try
                try
                    set urlList to URL of tabs of winRef
                end try
                try
                    set keyList to id of tabs of winRef
                end try
                try
                    set pinList to \(style.pinnedList)
                end try
                repeat with t from 1 to (count of titleList)
                    set ttl to ""
                    try
                        set ttl to (item t of titleList) as text
                    end try
                    set u to ""
                    try
                        set u to (item t of urlList) as text
                    end try
                    set k to ""
                    try
                        set k to (item t of keyList) as text
                    end try
                    set pinned to "false"
                    try
                        set pinned to (\(style.pinnedTest)) as text
                    end try
                    set output to output & w & tb & t & tb & ttl & tb & u & tb & k & tb & ((k is activeKey) as text) & tb & winName & tb & "" & tb & pinned & nl
                end repeat
            end repeat
        end tell
        return output
        """
    }

    private static func run(script: String) -> [String]? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        process.standardOutput = output
        process.standardError = Pipe()
        do {
            try process.run()
            // A browser with hundreds of tabs can take seconds; never wait more than a few.
            let killer = DispatchWorkItem { if process.isRunning { process.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: killer)
            // Drain before waiting: output past the pipe buffer would otherwise block osascript forever.
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            killer.cancel()
            guard process.terminationStatus == 0 else { return nil }
            return String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).map(String.init)
        } catch {
            return nil
        }
    }
}
