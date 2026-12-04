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
        case activeTab(selectVerb: String)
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
            case .activeTab: BrowserTabs.activeTabScript(name: processName)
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
            case .activeTab(let verb):
                """
                tell application "\(processName)"
                    activate
                    \(verb) tab \(tab) of window \(window)
                end tell
                """
            }
        }
    }

    private static let browsers = [
        Browser(name: "Safari", bundleID: "com.apple.Safari", processName: "Safari", kind: .safari),
        Browser(name: "Google Chrome", bundleID: "com.google.Chrome", processName: "Google Chrome", kind: .chromium),
        Browser(name: "Arc", bundleID: "company.thebrowser.Browser", processName: "Arc", kind: .activeTab(selectVerb: "select")),
        Browser(name: "Dia", bundleID: "company.thebrowser.dia", processName: "Dia", kind: .activeTab(selectVerb: "focus")),
        Browser(name: "Brave Browser", bundleID: "com.brave.Browser", processName: "Brave Browser", kind: .chromium),
        Browser(name: "Microsoft Edge", bundleID: "com.microsoft.edgemac", processName: "Microsoft Edge", kind: .chromium),
        Browser(name: "Vivaldi", bundleID: "com.vivaldi.Vivaldi", processName: "Vivaldi", kind: .chromium)
    ]

    static func handles(bundleID: String?) -> Bool {
        browsers.contains { $0.bundleID == bundleID }
    }

    static func snapshot() -> [BrowserTab] {
        browsers.flatMap { browser in
            guard !NSRunningApplication.runningApplications(withBundleIdentifier: browser.bundleID).isEmpty else { return [BrowserTab]() }
            return (run(script: browser.listScript) ?? []).compactMap { parse($0, browser: browser) }
        }
    }

    private static func parse(_ line: String, browser: Browser) -> BrowserTab? {
        let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard fields.count >= 4,
              let windowIndex = Int(fields[0]),
              let tabIndex = Int(fields[1]),
              !fields[2].isEmpty else { return nil }
        var tab = BrowserTab(
            id: "\(browser.bundleID):\(windowIndex):\(tabIndex)",
            browserName: browser.name,
            bundleID: browser.bundleID,
            windowIndex: windowIndex,
            tabIndex: tabIndex,
            title: fields[2],
            url: fields[3]
        )
        if fields.count > 4 { tab.key = fields[4] }
        if fields.count > 5 { tab.isActive = fields[5] == "true" }
        if fields.count > 6 { tab.windowName = fields[6] }
        if fields.count > 7 { tab.windowBounds = bounds(from: fields[7]) }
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
        DispatchQueue.global(qos: .userInitiated).async {
            let tabs = snapshot()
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
    tell application "Safari"
        set output to ""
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
            repeat with t from 1 to (count of tabs of winRef)
                set tabRef to item t of tabs of winRef
                set ttl to ""
                try
                    set ttl to (name of tabRef) as text
                end try
                set u to ""
                try
                    set u to (URL of tabRef) as text
                end try
                set output to output & w & tab & t & tab & ttl & tab & u & tab & winID & "|" & u & tab & ((activeIndex is t) as text) & tab & winName & tab & (item 1 of b) & "," & (item 2 of b) & "," & (item 3 of b) & "," & (item 4 of b) & return
            end repeat
        end repeat
        return output
    end tell
    """

    static func chromiumScript(name: String) -> String {
        """
        tell application "\(name)"
            set output to ""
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
                repeat with t from 1 to (count of tabs of winRef)
                    set tabRef to item t of tabs of winRef
                    set tabKey to ""
                    try
                        set tabKey to (id of tabRef) as text
                    end try
                    set ttl to ""
                    try
                        set ttl to (title of tabRef) as text
                    end try
                    set u to ""
                    try
                        set u to (URL of tabRef) as text
                    end try
                    set output to output & w & tab & t & tab & ttl & tab & u & tab & tabKey & tab & ((activeIndex is t) as text) & tab & winName & tab & (item 1 of b) & "," & (item 2 of b) & "," & (item 3 of b) & "," & (item 4 of b) & return
                end repeat
            end repeat
            return output
        end tell
        """
    }

    static func activeTabScript(name: String) -> String {
        """
        tell application "\(name)"
            set output to ""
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
                repeat with t from 1 to (count of tabs of winRef)
                    set tabRef to item t of tabs of winRef
                    set tabKey to ""
                    try
                        set tabKey to (id of tabRef) as text
                    end try
                    set ttl to ""
                    try
                        set ttl to (title of tabRef) as text
                    end try
                    set u to ""
                    try
                        set u to (URL of tabRef) as text
                    end try
                    set output to output & w & tab & t & tab & ttl & tab & u & tab & tabKey & tab & ((tabKey is activeKey) as text) & tab & winName & tab & "" & return
                end repeat
            end repeat
            return output
        end tell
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
            DispatchQueue.global().asyncAfter(deadline: .now() + 3, execute: killer)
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
