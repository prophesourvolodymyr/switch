import AppKit
import Combine

struct ProjectRecord: Codable, Identifiable, Equatable, Hashable {
    var bundleID: String
    var appName: String
    var path: String
    var firstSeen: Date
    var lastSeen: Date
    var seenCount: Int

    var id: String { ProjectRecord.key(bundleID: bundleID, path: path) }
    var name: String { (path as NSString).lastPathComponent }

    var abbreviatedPath: String { PathText.abbreviated(path) }

    nonisolated static func key(bundleID: String, path: String) -> String { bundleID + "|" + path }

    private enum CodingKeys: String, CodingKey {
        case bundleID, appName, path, firstSeen, lastSeen, seenCount
    }
}

enum ProjectSuggestions {
    nonisolated static func rank(
        records: [ProjectRecord],
        text: String,
        openKeys: Set<String>,
        windows: [WindowInfo],
        exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) },
        limit: Int = 8
    ) -> [ProjectRecord] {
        let query = LauncherNames.key(text)
        guard !query.isEmpty else { return [] }
        var scored: [(ProjectRecord, Int)] = []
        for record in records {
            guard !openKeys.contains(record.id),
                  !windows.contains(where: { $0.bundleID == record.bundleID && LauncherResolver.titleContains($0.title, record.name) })
            else { continue }
            let haystack = LauncherNames.key(record.name + " " + record.appName)
            guard let score = fuzzy(pattern: query, target: haystack), exists(record.path) else { continue }
            scored.append((record, score))
        }
        scored.sort { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
            return lhs.0.lastSeen > rhs.0.lastSeen
        }
        return scored.prefix(limit).map(\.0)
    }

    nonisolated static func fuzzy(pattern: String, target: String) -> Int? {
        let pat = Array(pattern)
        let tgt = Array(target)
        var score = 0
        var patIdx = 0
        var lastMatch = -1
        for (i, c) in tgt.enumerated() {
            guard patIdx < pat.count else { break }
            if c == pat[patIdx] {
                score += 1
                if lastMatch == i - 1 { score += 5 }
                if i == 0 || !tgt[i - 1].isLetter { score += 3 }
                lastMatch = i
                patIdx += 1
            }
        }
        return patIdx == pat.count ? score : nil
    }
}

@MainActor
final class ProjectHistory: ObservableObject {
    static var shared = ProjectHistory()
    nonisolated static let capacity = 300

    private struct File: Codable {
        var version: Int
        var records: [ProjectRecord]
    }

    @Published private(set) var records: [ProjectRecord] = []
    private(set) var openKeys: Set<String> = []
    private let fileURL: URL

    init(directory: URL = SavedWindowStore.defaultDirectory) {
        fileURL = directory.appendingPathComponent("project-history.json")
        load()
    }

    func ingest(_ observed: [(bundleID: String, appName: String, projects: [DetectedProject])], now: Date = Date()) {
        var open = Set<String>()
        var next = records
        var changed = false
        for group in observed {
            for project in group.projects {
                let key = ProjectRecord.key(bundleID: group.bundleID, path: project.root)
                open.insert(key)
                if let index = next.firstIndex(where: { $0.id == key }) {
                    if now.timeIntervalSince(next[index].lastSeen) > 60 {
                        next[index].lastSeen = now
                        next[index].seenCount += 1
                        changed = true
                    }
                } else {
                    next.append(ProjectRecord(bundleID: group.bundleID, appName: group.appName, path: project.root, firstSeen: now, lastSeen: now, seenCount: 1))
                    changed = true
                }
            }
        }
        openKeys = open
        guard changed else { return }
        if next.count > Self.capacity {
            next = Array(next.sorted { $0.lastSeen > $1.lastSeen }.prefix(Self.capacity))
        }
        records = next
        persist()
    }

    func suggestions(for text: String, windows: [WindowInfo], limit: Int = 8) -> [ProjectRecord] {
        ProjectSuggestions.rank(records: records, text: text, openKeys: openKeys, windows: windows, limit: limit)
    }

    func forget(_ id: String) {
        records.removeAll { $0.id == id }
        persist()
    }

    func clear() {
        records = []
        openKeys = []
        persist()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let file = try? JSONDecoder.saved.decode(File.self, from: data) else { return }
        records = file.records
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder.saved.encode(File(version: 1, records: records)).write(to: fileURL, options: .atomic)
        } catch {
            NSLog("ProjectHistory: could not save: \(error.localizedDescription)")
        }
    }
}
