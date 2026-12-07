import Foundation

struct DetectedProject: Hashable, Codable {
    var root: String
    var cwd: String

    var name: String { (root as NSString).lastPathComponent }
}

enum TerminalProjects {
    nonisolated static let bundleIDs: Set<String> = [
        "com.mitchellh.ghostty",
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "com.github.wez.wezterm",
        "net.kovidgoyal.kitty",
        "org.alacritty",
    ]

    nonisolated private static let shellNames: Set<String> = [
        "zsh", "bash", "fish", "sh", "dash", "ksh", "tcsh", "csh", "nu", "xonsh", "elvish", "pwsh",
    ]

    nonisolated private static let maxDepth = 6

    nonisolated private static let systemPrefixes = [
        "/System", "/usr", "/bin", "/sbin", "/etc", "/var", "/private/var", "/Library", "/Applications",
    ]

    nonisolated static func isTerminal(bundleID: String?) -> Bool {
        bundleID.map { bundleIDs.contains($0) } ?? false
    }

    nonisolated static func scan(appPID: pid_t) -> [DetectedProject] {
        guard appPID > 0 else { return [] }
        var shells: [pid_t] = []
        var frontier: [pid_t] = [appPID]
        var seen: Set<pid_t> = [appPID]
        for _ in 0..<maxDepth {
            var next: [pid_t] = []
            for parent in frontier {
                for child in childPIDs(of: parent) where seen.insert(child).inserted {
                    next.append(child)
                    if let name = processName(child), shellNames.contains(name) {
                        shells.append(child)
                    }
                }
            }
            if next.isEmpty { break }
            frontier = next
        }
        shells.sort()

        var projects: [DetectedProject] = []
        var roots: Set<String> = []
        for shell in shells {
            guard let cwd = currentDirectory(of: shell),
                  let root = projectRoot(forDirectory: cwd),
                  roots.insert(root).inserted
            else { continue }
            projects.append(DetectedProject(root: root, cwd: cwd))
        }
        return projects
    }

    nonisolated private static func childPIDs(of pid: pid_t) -> [pid_t] {
        var capacity = 128
        while true {
            var buffer = [pid_t](repeating: 0, count: capacity)
            let count = Int(proc_listchildpids(pid, &buffer, Int32(capacity * MemoryLayout<pid_t>.size)))
            if count <= 0 { return [] }
            if count < capacity { return buffer[0..<count].filter { $0 > 0 } }
            capacity *= 2
            if capacity > 1 << 16 { return buffer.filter { $0 > 0 } }
        }
    }

    nonisolated private static func processName(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 64)
        let length = proc_name(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        var name = String(cString: buffer)
        while name.hasPrefix("-") { name.removeFirst() }
        return name.isEmpty ? nil : name
    }

    nonisolated private static func currentDirectory(of pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafePointer(to: &info.pvi_cdir.vip_path) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
        return path.isEmpty ? nil : path
    }

    nonisolated static func projectRoot(forDirectory path: String, home: String = NSHomeDirectory()) -> String? {
        let path = trimmed(path)
        let home = trimmed(home)
        guard path.hasPrefix("/") else { return nil }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return nil
        }

        let insideHome = path == home || path.hasPrefix(home + "/")
        var current = path
        while current != "/", current != home {
            if FileManager.default.fileExists(atPath: current + "/.git") { return current }
            let parent = (current as NSString).deletingLastPathComponent
            if parent == current || parent.isEmpty { break }
            current = parent
        }

        if path == "/" || path == home { return nil }
        if (path as NSString).deletingLastPathComponent == home { return nil }
        if path == "/tmp" || path == "/private/tmp" { return nil }
        if !insideHome {
            for prefix in systemPrefixes where path == prefix || path.hasPrefix(prefix + "/") { return nil }
        }
        return path
    }

    nonisolated private static func trimmed(_ path: String) -> String {
        var result = path
        while result.count > 1, result.hasSuffix("/") { result.removeLast() }
        return result
    }

    nonisolated static func bestMatch(title: String, among projects: [DetectedProject]) -> DetectedProject? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let lowered = title.lowercased()
        let home = NSHomeDirectory()
        var tail: String?
        for ellipsis in ["…", "..."] where lowered.hasPrefix(ellipsis) {
            tail = String(lowered.dropFirst(ellipsis.count))
        }

        struct Candidate {
            var project: DetectedProject
            var rootInTitle: Bool
            var nameLength: Int
            var end: Int
        }

        var best: Candidate?
        for project in projects {
            let name = project.name
            guard !name.isEmpty, let end = matchEnd(of: name, in: title) else { continue }
            let root = project.root.lowercased()
            var abbreviated = root
            if root.hasPrefix(home.lowercased() + "/") {
                abbreviated = "~" + root.dropFirst(home.count)
            }
            var rootInTitle = lowered.contains(root) || lowered.contains(abbreviated)
            if !rootInTitle, let tail, tail.hasPrefix("/"), root.hasSuffix(tail) { rootInTitle = true }
            let candidate = Candidate(project: project, rootInTitle: rootInTitle, nameLength: name.count, end: end)
            guard let current = best else {
                best = candidate
                continue
            }
            let better: Bool
            if candidate.rootInTitle != current.rootInTitle {
                better = candidate.rootInTitle
            } else if candidate.nameLength != current.nameLength {
                better = candidate.nameLength > current.nameLength
            } else {
                better = candidate.end > current.end
            }
            if better { best = candidate }
        }
        return best?.project
    }

    nonisolated private static func matchEnd(of name: String, in title: String) -> Int? {
        let wholeComponentOnly = name.count < 3
        var result: Int?
        var searchStart = title.startIndex
        while searchStart < title.endIndex,
              let range = title.range(of: name, options: .caseInsensitive, range: searchStart..<title.endIndex) {
            let before = range.lowerBound == title.startIndex ? nil : title[title.index(before: range.lowerBound)]
            let after = range.upperBound == title.endIndex ? nil : title[range.upperBound]
            let accepted: Bool
            if wholeComponentOnly {
                accepted = (before == nil || before == "/") && (after == nil || after == "/")
            } else {
                accepted = !(before?.isAlphanumeric ?? false) && !(after?.isAlphanumeric ?? false)
            }
            if accepted { result = title.distance(from: title.startIndex, to: range.upperBound) }
            searchStart = title.index(after: range.lowerBound)
        }
        return result
    }
}

private extension Character {
    nonisolated var isAlphanumeric: Bool { isLetter || isNumber }
}

enum EditorProjects {
    nonisolated static let bundleIDs: Set<String> = [
        "com.microsoft.VSCode",
        "com.microsoft.VSCodeInsiders",
        "com.todesktop.230313mzl4w4u92",
        "com.vscodium",
        "com.exafunction.windsurf",
    ]

    nonisolated private static let supportFolders: [String: String] = [
        "com.microsoft.VSCode": "Code",
        "com.microsoft.VSCodeInsiders": "Code - Insiders",
        "com.todesktop.230313mzl4w4u92": "Cursor",
        "com.vscodium": "VSCodium",
        "com.exafunction.windsurf": "Windsurf",
    ]

    nonisolated private static let appNames: Set<String> = [
        "Visual Studio Code",
        "Visual Studio Code - Insiders",
        "Cursor",
        "VSCodium",
        "Windsurf",
    ]

    nonisolated private static let titleSeparator = " \u{2014} "

    nonisolated static var defaultSupportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support", isDirectory: true)
    }

    nonisolated static func supports(bundleID: String?) -> Bool {
        bundleID.map { bundleIDs.contains($0) } ?? false
    }

    nonisolated static func openProjects(
        bundleID: String,
        supportDirectory: URL = EditorProjects.defaultSupportDirectory
    ) -> [DetectedProject] {
        guard let state = windowsState(bundleID: bundleID, supportDirectory: supportDirectory) else { return [] }
        var projects: [DetectedProject] = []
        var seen: Set<String> = []
        for uri in openedFolderURIs(in: state) {
            guard let path = existingFolder(fromURI: uri), seen.insert(path).inserted else { continue }
            projects.append(DetectedProject(root: path, cwd: path))
        }
        return projects
    }

    nonisolated static func resolve(
        name: String,
        bundleID: String,
        supportDirectory: URL = EditorProjects.defaultSupportDirectory
    ) -> String? {
        guard !name.isEmpty,
              let state = windowsState(bundleID: bundleID, supportDirectory: supportDirectory)
        else { return nil }
        let uris = openedFolderURIs(in: state) + backupFolderURIs(in: state) + profileWorkspaceURIs(in: state)
        for uri in uris {
            guard let path = existingFolder(fromURI: uri),
                  (path as NSString).lastPathComponent.caseInsensitiveCompare(name) == .orderedSame
            else { continue }
            return path
        }
        return nil
    }

    nonisolated static func projectName(fromTitle title: String, bundleID: String) -> String? {
        guard supports(bundleID: bundleID) else { return nil }
        var segments = title.components(separatedBy: titleSeparator)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        while let last = segments.last, last.isEmpty { segments.removeLast() }
        if let last = segments.last, appNames.contains(last) { segments.removeLast() }
        guard let project = segments.last, !project.isEmpty else { return nil }
        if segments.count == 1 {
            var single = project
            if single.hasPrefix("●") {
                single = String(single.dropFirst()).trimmingCharacters(in: .whitespaces)
            }
            guard !single.isEmpty, (single as NSString).pathExtension.isEmpty else { return nil }
            return single
        }
        return project
    }

    nonisolated private static func windowsState(bundleID: String, supportDirectory: URL) -> [String: Any]? {
        guard let folder = supportFolders[bundleID] else { return nil }
        let file = supportDirectory
            .appendingPathComponent(folder, isDirectory: true)
            .appendingPathComponent("User/globalStorage/storage.json")
        guard let data = try? Data(contentsOf: file),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return root
    }

    nonisolated private static func windows(in root: [String: Any]) -> [[String: Any]] {
        guard let state = root["windowsState"] as? [String: Any] else { return [] }
        var result: [[String: Any]] = []
        if let opened = state["openedWindows"] as? [[String: Any]] { result += opened }
        if let last = state["lastActiveWindow"] as? [String: Any] { result.append(last) }
        return result
    }

    nonisolated private static func openedFolderURIs(in root: [String: Any]) -> [String] {
        windows(in: root).compactMap { $0["folder"] as? String }
    }

    nonisolated private static func backupFolderURIs(in root: [String: Any]) -> [String] {
        var sources = windows(in: root)
        sources.append(root)
        var result: [String] = []
        for source in sources {
            guard let backup = source["backupWorkspaces"] as? [String: Any],
                  let folders = backup["folders"] as? [[String: Any]]
            else { continue }
            result += folders.compactMap { $0["folderUri"] as? String }
        }
        return result
    }

    nonisolated private static func profileWorkspaceURIs(in root: [String: Any]) -> [String] {
        var sources = windows(in: root)
        sources.append(root)
        var result: [String] = []
        for source in sources {
            guard let associations = source["profileAssociations"] as? [String: Any],
                  let workspaces = associations["workspaces"] as? [String: Any]
            else { continue }
            result += workspaces.keys.sorted()
        }
        return result
    }

    nonisolated private static func existingFolder(fromURI uri: String) -> String? {
        guard let url = URL(string: uri), url.scheme == "file" else { return nil }
        let path = url.path
        var isDirectory: ObjCBool = false
        guard path.hasPrefix("/"),
              FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
              isDirectory.boolValue
        else { return nil }
        return path
    }
}
