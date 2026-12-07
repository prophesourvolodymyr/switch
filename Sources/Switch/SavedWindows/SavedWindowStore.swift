import AppKit
import Combine

@MainActor
final class SavedWindowStore: ObservableObject {
    static var shared = SavedWindowStore()

    private struct File: Codable {
        var version: Int
        var windows: [SavedWindow]
    }

    @Published private(set) var windows: [SavedWindow] = []
    private var nameIndex: [String: UUID] = [:]
    private let directory: URL

    nonisolated static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SwitchinTosh", isDirectory: true)
            .appendingPathComponent("SavedWindows", isDirectory: true)
    }

    init(directory: URL = SavedWindowStore.defaultDirectory) {
        self.directory = directory
        load()
    }

    private var fileURL: URL { directory.appendingPathComponent("saved-windows.json") }
    private var previewsURL: URL { directory.appendingPathComponent("previews", isDirectory: true) }

    func window(withID id: UUID) -> SavedWindow? {
        windows.first { $0.id == id }
    }

    func match(name text: String) -> SavedWindow? {
        let key = LauncherNames.key(text)
        guard !key.isEmpty, let id = nameIndex[key] else { return nil }
        return window(withID: id)
    }

    func owner(ofName name: String, excluding id: UUID? = nil) -> SavedWindow? {
        guard let hit = match(name: name), hit.id != id else { return nil }
        return hit
    }

    func existing(for draft: SavedWindowDraft) -> SavedWindow? {
        windows.first { $0.sameTarget(as: draft) }
    }

    @discardableResult
    func save(draft: SavedWindowDraft, names: [String], replacing id: UUID? = nil, now: Date = Date()) -> SavedWindow? {
        let cleaned = Self.cleaned(names)
        guard !cleaned.isEmpty else { return nil }
        var entry: SavedWindow
        if let id, let current = window(withID: id) {
            entry = current
            entry.names = cleaned
            entry.kind = draft.kind
            entry.bundleID = draft.bundleID
            entry.appName = draft.appName
            entry.title = draft.title
            entry.url = draft.url
            entry.siteMatch = draft.siteMatch
            entry.path = draft.path
            entry.matchText = draft.matchText
        } else {
            entry = draft.makeWindow(names: cleaned, now: now)
        }
        upsert(entry)
        return entry
    }

    func upsert(_ entry: SavedWindow) {
        var entry = entry
        entry.names = Self.cleaned(entry.names)
        guard !entry.names.isEmpty else { return }
        let claimed = Set(entry.names.map(LauncherNames.key))
        var next = windows.compactMap { other -> SavedWindow? in
            guard other.id != entry.id else { return other }
            var kept = other
            kept.names.removeAll { claimed.contains(LauncherNames.key($0)) }
            return kept.names.isEmpty ? nil : kept
        }
        if let index = next.firstIndex(where: { $0.id == entry.id }) {
            next[index] = entry
        } else {
            next.append(entry)
        }
        apply(next)
    }

    func delete(_ id: UUID) {
        apply(windows.filter { $0.id != id })
        try? FileManager.default.removeItem(at: previewURL(for: id))
    }

    func recordUse(_ id: UUID, now: Date = Date()) {
        guard let index = windows.firstIndex(where: { $0.id == id }) else { return }
        var next = windows
        next[index].useCount += 1
        next[index].lastUsedAt = now
        apply(next)
    }

    func previewURL(for id: UUID) -> URL {
        previewsURL.appendingPathComponent(id.uuidString + ".jpg")
    }

    func preview(for id: UUID) -> NSImage? {
        NSImage(contentsOf: previewURL(for: id))
    }

    func savePreview(_ image: NSImage, for id: UUID, maxSide: CGFloat = 480) {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let scale = min(1, maxSide / CGFloat(max(cg.width, cg.height)))
        let width = max(1, Int(CGFloat(cg.width) * scale))
        let height = max(1, Int(CGFloat(cg.height) * scale))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return }
        context.interpolationQuality = .high
        context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let scaled = context.makeImage() else { return }
        let rep = NSBitmapImageRep(cgImage: scaled)
        guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.72]) else { return }
        try? FileManager.default.createDirectory(at: previewsURL, withIntermediateDirectories: true)
        try? data.write(to: previewURL(for: id), options: .atomic)
        objectWillChange.send()
    }

    private static func cleaned(_ names: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for raw in names {
            guard let name = LauncherNames.clean(raw), seen.insert(LauncherNames.key(name)).inserted else { continue }
            result.append(name)
            if result.count == LauncherNames.maxPerWindow { break }
        }
        return result
    }

    private func apply(_ next: [SavedWindow]) {
        windows = next
        nameIndex = Dictionary(
            next.flatMap { entry in entry.names.map { (LauncherNames.key($0), entry.id) } },
            uniquingKeysWith: { first, _ in first }
        )
        persist()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let file = try? JSONDecoder.saved.decode(File.self, from: data) else { return }
        windows = file.windows
        nameIndex = Dictionary(
            file.windows.flatMap { entry in entry.names.map { (LauncherNames.key($0), entry.id) } },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder.saved.encode(File(version: 1, windows: windows))
            try data.write(to: fileURL, options: .atomic)
        } catch {
            NSLog("SavedWindowStore: could not save: \(error.localizedDescription)")
        }
    }
}

extension JSONEncoder {
    nonisolated static var saved: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

extension JSONDecoder {
    nonisolated static var saved: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
