import Foundation

enum SavedWindowKind: String, Codable, CaseIterable, Identifiable {
    case app
    case website
    case project

    var id: String { rawValue }

    var label: String {
        switch self {
        case .app: "App"
        case .website: "Website"
        case .project: "Project"
        }
    }

    var symbol: String {
        switch self {
        case .app: "app.dashed"
        case .website: "globe"
        case .project: "folder"
        }
    }
}

enum SiteMatch: String, Codable, CaseIterable, Identifiable {
    case page
    case host

    var id: String { rawValue }

    var label: String {
        switch self {
        case .page: "This page"
        case .host: "Whole site"
        }
    }
}

enum LauncherNames {
    nonisolated static let maxLength = 32
    nonisolated static let maxPerWindow = 8

    nonisolated static func isTypable(_ character: Character) -> Bool {
        character.isLetter || character == " " || character == "-" || character == "."
    }

    nonisolated static func clean(_ raw: String) -> String? {
        let kept = raw.filter(isTypable)
        let words = kept.lowercased().split(whereSeparator: { $0 == " " }).joined(separator: " ")
        let trimmed = String(words.prefix(maxLength)).trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : trimmed
    }

    nonisolated static func key(_ name: String) -> String {
        let latin = name.applyingTransform(.toLatin, reverse: false) ?? name
        let folded = latin.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return folded.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}

enum PathText {
    nonisolated static func abbreviated(_ path: String, home: String = NSHomeDirectory()) -> String {
        path == home ? "~" : path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }
}

enum SiteURL {
    nonisolated static func parts(_ string: String) -> (host: String, path: String)? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let withScheme = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let components = URLComponents(string: withScheme), var host = components.host?.lowercased(), !host.isEmpty else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        var path = components.path
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        if path == "/" { path = "" }
        return (host, path)
    }

    nonisolated static func matches(saved: String, candidate: String, mode: SiteMatch) -> Bool {
        guard let want = parts(saved), let have = parts(candidate), want.host == have.host else { return false }
        guard mode == .page, !want.path.isEmpty else { return true }
        return have.path == want.path || have.path.hasPrefix(want.path + "/")
    }

    nonisolated static func normalized(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard parts(trimmed) != nil else { return nil }
        return trimmed.contains("://") ? trimmed : "https://" + trimmed
    }
}

struct SavedWindowDraft: Equatable {
    var kind: SavedWindowKind
    var bundleID: String
    var appName: String
    var title: String
    var url: String?
    var siteMatch: SiteMatch = .page
    var path: String?
    var matchText: String?

    func makeWindow(names: [String], id: UUID = UUID(), now: Date = Date()) -> SavedWindow {
        SavedWindow(
            id: id,
            names: names,
            kind: kind,
            bundleID: bundleID,
            appName: appName,
            title: title,
            url: url,
            siteMatch: siteMatch,
            path: path,
            matchText: matchText,
            createdAt: now,
            lastUsedAt: nil,
            useCount: 0
        )
    }
}

struct SavedWindow: Codable, Identifiable, Equatable {
    var id: UUID
    var names: [String]
    var kind: SavedWindowKind
    var bundleID: String
    var appName: String
    var title: String
    var url: String?
    var siteMatch: SiteMatch
    var path: String?
    var matchText: String?
    var createdAt: Date
    var lastUsedAt: Date?
    var useCount: Int

    var displayName: String { names.first ?? title }

    var host: String? { url.flatMap { SiteURL.parts($0)?.host } }

    var abbreviatedPath: String? { path.map { PathText.abbreviated($0) } }

    var summary: String {
        switch kind {
        case .app: appName
        case .website: "\(host ?? url ?? title) in \(appName)"
        case .project: "\(abbreviatedPath ?? matchText ?? title) in \(appName)"
        }
    }

    func sameTarget(as draft: SavedWindowDraft) -> Bool {
        guard kind == draft.kind, bundleID == draft.bundleID else { return false }
        switch kind {
        case .app: return true
        case .website:
            guard let url, let other = draft.url else { return false }
            return SiteURL.parts(url)?.host == SiteURL.parts(other)?.host && SiteURL.parts(url)?.path == SiteURL.parts(other)?.path
        case .project:
            if let path, let other = draft.path { return path == other }
            return matchText != nil && matchText == draft.matchText
        }
    }
}
