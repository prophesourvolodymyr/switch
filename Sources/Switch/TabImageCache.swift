import AppKit

@MainActor
final class TabImageCache: ObservableObject {
    static let shared = TabImageCache()

    @Published private(set) var revision = 0

    private struct Entry {
        var image: NSImage
        var storedAt: Date
        var lastUsed: UInt64
    }

    private var entries: [String: Entry] = [:]
    private var clock: UInt64 = 0
    private let capacity: Int
    private let lifetime: TimeInterval

    init(capacity: Int = 60, lifetime: TimeInterval = 6 * 3600) {
        self.capacity = capacity
        self.lifetime = lifetime
    }

    var count: Int { entries.count }

    nonisolated static func owner(bundleID: String?, pid: pid_t) -> String {
        bundleID ?? "pid:\(pid)"
    }

    nonisolated static func key(bundleID: String?, pid: pid_t, tab: String) -> String {
        "\(owner(bundleID: bundleID, pid: pid))|\(tab)"
    }

    func image(for key: String) -> NSImage? {
        guard var entry = entries[key] else { return nil }
        guard Date().timeIntervalSince(entry.storedAt) <= lifetime else {
            entries[key] = nil
            return nil
        }
        clock &+= 1
        entry.lastUsed = clock
        entries[key] = entry
        return entry.image
    }

    func store(_ image: NSImage, for key: String) {
        if let existing = entries[key], existing.image === image { return }
        clock &+= 1
        entries[key] = Entry(image: image, storedAt: Date(), lastUsed: clock)
        if entries.count > capacity, let oldest = entries.min(by: { $0.value.lastUsed < $1.value.lastUsed })?.key {
            entries[oldest] = nil
        }
        revision &+= 1
    }

    func prune(bundleID: String?, pid: pid_t, keeping tabKeys: Set<String>) {
        let prefix = Self.key(bundleID: bundleID, pid: pid, tab: "")
        let keep = Set(tabKeys.map { Self.key(bundleID: bundleID, pid: pid, tab: $0) })
        let removed = entries.keys.filter { $0.hasPrefix(prefix) && !keep.contains($0) }
        guard !removed.isEmpty else { return }
        for key in removed { entries[key] = nil }
        revision &+= 1
    }

    func purge(keepingOwners live: Set<String>) {
        let now = Date()
        let removed = entries.filter { key, entry in
            let owner = String(key.prefix { $0 != "|" })
            return !live.contains(owner) || now.timeIntervalSince(entry.storedAt) > lifetime
        }.map(\.key)
        guard !removed.isEmpty else { return }
        for key in removed { entries[key] = nil }
        revision &+= 1
    }

    static func runningOwners() -> Set<String> {
        var owners = Set<String>()
        for app in NSWorkspace.shared.runningApplications {
            owners.insert("pid:\(app.processIdentifier)")
            if let bundleID = app.bundleIdentifier { owners.insert(bundleID) }
        }
        return owners
    }
}

@MainActor
enum AppIcons {
    private static var cache: [String: NSImage] = [:]

    static func icon(bundleID: String?, pid: pid_t) -> NSImage? {
        let key = bundleID ?? "pid:\(pid)"
        if let cached = cache[key] { return cached }
        let app = bundleID.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first }
        let found = (app ?? NSRunningApplication(processIdentifier: pid))?.icon ?? installedIcon(bundleID: bundleID)
        guard let icon = found else { return nil }
        if cache.count > 256 { cache.removeAll() }
        cache[key] = icon
        return icon
    }

    private static func installedIcon(bundleID: String?) -> NSImage? {
        guard let bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}
