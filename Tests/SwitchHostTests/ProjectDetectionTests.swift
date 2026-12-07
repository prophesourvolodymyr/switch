import XCTest
@testable import SwitchinTosh

final class ProjectDetectionTests: XCTestCase {
    private var base = ""
    private var home = ""
    private var spawned: [Process] = []

    override func setUpWithError() throws {
        base = "/private/tmp/ProjectDetectionTests-\(UUID().uuidString)"
        home = base + "/home"
        try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
    }

    override func tearDown() {
        for process in spawned where process.isRunning {
            killDescendants(of: process.processIdentifier)
            process.terminate()
            process.waitUntilExit()
        }
        spawned = []
        try? FileManager.default.removeItem(atPath: base)
    }

    private func killDescendants(of root: pid_t) {
        let lister = Process()
        lister.executableURL = URL(fileURLWithPath: "/bin/ps")
        lister.arguments = ["-axo", "pid=,ppid="]
        let pipe = Pipe()
        lister.standardOutput = pipe
        lister.standardError = FileHandle.nullDevice
        guard (try? lister.run()) != nil else { return }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        lister.waitUntilExit()
        var childrenByParent: [pid_t: [pid_t]] = [:]
        for line in (String(data: data, encoding: .utf8) ?? "").split(separator: "\n") {
            let fields = line.split(separator: " ").compactMap { pid_t($0) }
            if fields.count == 2 { childrenByParent[fields[1], default: []].append(fields[0]) }
        }
        var stack = childrenByParent[root] ?? []
        while let pid = stack.popLast() {
            stack += childrenByParent[pid] ?? []
            kill(pid, SIGKILL)
        }
    }

    @discardableResult
    private func makeDir(_ path: String) throws -> String {
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        return path
    }

    private func spawn(_ executable: String, _ arguments: [String], cwd: String? = nil) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let cwd { process.currentDirectoryURL = URL(fileURLWithPath: cwd) }
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        spawned.append(process)
    }

    private func spawnShell(in directory: String) throws {
        try spawn("/bin/zsh", ["-c", "cd '\(directory)'; sleep 20; true"], cwd: "/private/tmp")
    }

    private func waitForScan(timeout: TimeInterval = 5, _ condition: ([DetectedProject]) -> Bool) -> [DetectedProject] {
        let deadline = Date().addingTimeInterval(timeout)
        var result = TerminalProjects.scan(appPID: getpid())
        while !condition(result), Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
            result = TerminalProjects.scan(appPID: getpid())
        }
        return result
    }

    func testProjectRootFindsNearestGitDirectory() throws {
        let repo = try makeDir(home + "/work/repo")
        try makeDir(repo + "/.git")
        let nested = try makeDir(repo + "/a/b/c")
        XCTAssertEqual(TerminalProjects.projectRoot(forDirectory: nested, home: home), repo)
        XCTAssertEqual(TerminalProjects.projectRoot(forDirectory: repo, home: home), repo)
        XCTAssertEqual(TerminalProjects.projectRoot(forDirectory: nested + "/", home: home), repo)
    }

    func testProjectRootPrefersInnermostRepository() throws {
        let outer = try makeDir(home + "/work/outer")
        try makeDir(outer + "/.git")
        let inner = try makeDir(outer + "/vendor/inner")
        try makeDir(inner + "/.git")
        let src = try makeDir(inner + "/src")
        XCTAssertEqual(TerminalProjects.projectRoot(forDirectory: src, home: home), inner)
        XCTAssertEqual(TerminalProjects.projectRoot(forDirectory: outer + "/vendor", home: home), outer)
    }

    func testProjectRootAcceptsGitFile() throws {
        let worktree = try makeDir(home + "/work/worktree")
        try "gitdir: /elsewhere".write(toFile: worktree + "/.git", atomically: true, encoding: .utf8)
        let sub = try makeDir(worktree + "/src")
        XCTAssertEqual(TerminalProjects.projectRoot(forDirectory: sub, home: home), worktree)
    }

    func testProjectRootWithoutGitReturnsDirectoryItself() throws {
        let plain = try makeDir(home + "/work/plain")
        XCTAssertEqual(TerminalProjects.projectRoot(forDirectory: plain, home: home), plain)
        let deep = try makeDir(plain + "/deeper")
        XCTAssertEqual(TerminalProjects.projectRoot(forDirectory: deep, home: home), deep)
    }

    func testProjectRootNeverReturnsHomeOrRoot() throws {
        try makeDir(home + "/.git")
        XCTAssertNil(TerminalProjects.projectRoot(forDirectory: home, home: home))
        XCTAssertNil(TerminalProjects.projectRoot(forDirectory: home + "/", home: home))
        XCTAssertNil(TerminalProjects.projectRoot(forDirectory: "/", home: home))
        let downloads = try makeDir(home + "/Downloads")
        XCTAssertNil(TerminalProjects.projectRoot(forDirectory: downloads, home: home))
        let nested = try makeDir(home + "/Downloads/stuff")
        XCTAssertEqual(TerminalProjects.projectRoot(forDirectory: nested, home: home), nested)
    }

    func testProjectRootStopsAtHomeWhenGitLivesAboveIt() throws {
        try makeDir(base + "/.git")
        let plain = try makeDir(home + "/work/plain")
        XCTAssertEqual(TerminalProjects.projectRoot(forDirectory: plain, home: home), plain)
    }

    func testProjectRootRejectsTmpAndSystemDirectories() {
        XCTAssertNil(TerminalProjects.projectRoot(forDirectory: "/tmp", home: home))
        XCTAssertNil(TerminalProjects.projectRoot(forDirectory: "/private/tmp", home: home))
        for path in ["/usr/bin", "/bin", "/System/Library", "/Library", "/Applications", "/private/var", "/etc"] {
            guard FileManager.default.fileExists(atPath: path) else { continue }
            XCTAssertNil(TerminalProjects.projectRoot(forDirectory: path, home: home), path)
        }
    }

    func testProjectRootReturnsNonSystemPathUnderTmp() throws {
        let outside = try makeDir(base + "/outside/proj")
        XCTAssertEqual(TerminalProjects.projectRoot(forDirectory: outside, home: home), outside)
    }

    func testProjectRootRejectsInvalidPaths() throws {
        XCTAssertNil(TerminalProjects.projectRoot(forDirectory: "", home: home))
        XCTAssertNil(TerminalProjects.projectRoot(forDirectory: "relative/path", home: home))
        XCTAssertNil(TerminalProjects.projectRoot(forDirectory: home + "/missing", home: home))
        let file = home + "/work.txt"
        try "x".write(toFile: file, atomically: true, encoding: .utf8)
        XCTAssertNil(TerminalProjects.projectRoot(forDirectory: file, home: home))
    }

    func testProjectRootKeepsSymlinkPathAsGiven() throws {
        let repo = try makeDir(home + "/work/real")
        try makeDir(repo + "/.git")
        let link = home + "/work/link"
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: repo)
        XCTAssertEqual(TerminalProjects.projectRoot(forDirectory: link, home: home), link)
    }

    func testScanFindsShellWorkingDirectoryProjectRoot() throws {
        let repo = try makeDir(base + "/repo")
        try makeDir(repo + "/.git")
        let sub = try makeDir(repo + "/sub")
        try spawnShell(in: sub)
        let projects = waitForScan { !$0.isEmpty }
        XCTAssertEqual(projects, [DetectedProject(root: repo, cwd: sub)])
        XCTAssertEqual(projects.first?.name, "repo")
    }

    func testScanIgnoresNonShellChildren() throws {
        let shellRepo = try makeDir(base + "/shellrepo")
        try makeDir(shellRepo + "/.git")
        let otherRepo = try makeDir(base + "/otherrepo")
        try makeDir(otherRepo + "/.git")
        try spawn("/bin/sleep", ["20"], cwd: otherRepo)
        try spawnShell(in: shellRepo)
        let projects = waitForScan { !$0.isEmpty }
        XCTAssertEqual(projects.map(\.root), [shellRepo])
    }

    func testScanDedupesByRootKeepingFirstShellAndOrdersByPID() throws {
        let first = try makeDir(base + "/first")
        try makeDir(first + "/.git")
        let second = try makeDir(base + "/second")
        try makeDir(second + "/.git")
        let firstSub = try makeDir(first + "/sub")
        try spawnShell(in: firstSub)
        _ = waitForScan { $0.count >= 1 }
        try spawnShell(in: second)
        _ = waitForScan { $0.count >= 2 }
        try spawnShell(in: first)
        Thread.sleep(forTimeInterval: 0.5)
        let projects = waitForScan { $0.count >= 2 }
        XCTAssertEqual(projects, [
            DetectedProject(root: first, cwd: firstSub),
            DetectedProject(root: second, cwd: second),
        ])
    }

    func testScanDropsShellsWithoutProjectRoot() throws {
        try spawnShell(in: "/tmp")
        let repo = try makeDir(base + "/repo")
        try makeDir(repo + "/.git")
        try spawnShell(in: repo)
        let projects = waitForScan { !$0.isEmpty }
        XCTAssertEqual(projects.map(\.root), [repo])
    }

    func testScanHandlesDeadAndInvalidPIDs() {
        XCTAssertEqual(TerminalProjects.scan(appPID: 0), [])
        XCTAssertEqual(TerminalProjects.scan(appPID: -1), [])
        XCTAssertEqual(TerminalProjects.scan(appPID: 99_999_999), [])
        XCTAssertEqual(TerminalProjects.scan(appPID: 1).filter { $0.root.isEmpty }, [])
    }

    func testScanIsFastForManyShells() throws {
        var dirs: [String] = []
        for index in 0..<60 {
            let dir = try makeDir(base + "/many/p\(index)")
            try makeDir(dir + "/.git")
            dirs.append(dir)
        }
        let body = dirs.map { "(cd '\($0)'; sleep 20; true) &" }.joined(separator: " ")
        try spawn("/bin/zsh", ["-c", body + " wait"], cwd: "/private/tmp")
        let projects = waitForScan(timeout: 10) { $0.count >= 60 }
        XCTAssertEqual(projects.count, 60)
        var best = Double.infinity
        for _ in 0..<5 {
            let start = DispatchTime.now().uptimeNanoseconds
            _ = TerminalProjects.scan(appPID: getpid())
            best = min(best, Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
        }
        XCTAssertLessThan(best, 20)
    }

    private var sample: [DetectedProject] {
        [
            DetectedProject(root: "/Users/x/GSpace/Everthink/EverStore", cwd: "/Users/x/GSpace/Everthink/EverStore"),
            DetectedProject(root: "/Users/x/GSpace/Everthink", cwd: "/Users/x/GSpace/Everthink"),
            DetectedProject(root: "/private/tmp/x", cwd: "/private/tmp/x"),
            DetectedProject(root: NSHomeDirectory() + "/dev/blog", cwd: NSHomeDirectory() + "/dev/blog"),
            DetectedProject(root: "/other/blog", cwd: "/other/blog"),
        ]
    }

    func testBestMatchHandlesEllipsisAbbreviatedPath() {
        let match = TerminalProjects.bestMatch(title: "…/GSpace/Everthink/EverStore", among: sample)
        XCTAssertEqual(match?.name, "EverStore")
        let parent = TerminalProjects.bestMatch(title: "…/GSpace/Everthink", among: sample)
        XCTAssertEqual(parent?.name, "Everthink")
    }

    func testBestMatchPrefersFullRootThenTildeRoot() {
        XCTAssertEqual(TerminalProjects.bestMatch(title: "/private/tmp/x", among: sample)?.root, "/private/tmp/x")
        XCTAssertEqual(TerminalProjects.bestMatch(title: "~/dev/blog", among: sample)?.root, NSHomeDirectory() + "/dev/blog")
        XCTAssertEqual(TerminalProjects.bestMatch(title: "/other/blog", among: sample)?.root, "/other/blog")
    }

    func testBestMatchReturnsNilWithoutPathOrName() {
        XCTAssertNil(TerminalProjects.bestMatch(title: "zsh", among: sample))
        XCTAssertNil(TerminalProjects.bestMatch(title: "π > AGENT: Match widget styles", among: sample))
        XCTAssertNil(TerminalProjects.bestMatch(title: "", among: sample))
        XCTAssertNil(TerminalProjects.bestMatch(title: "~/dev/blog", among: []))
    }

    func testBestMatchRequiresBoundaries() {
        let blog = DetectedProject(root: "/a/blog", cwd: "/a/blog")
        XCTAssertNil(TerminalProjects.bestMatch(title: "blogger", among: [blog]))
        XCTAssertNil(TerminalProjects.bestMatch(title: "myblog", among: [blog]))
        XCTAssertNil(TerminalProjects.bestMatch(title: "blog2", among: [blog]))
        XCTAssertEqual(TerminalProjects.bestMatch(title: "my-blog", among: [blog]), blog)
        XCTAssertEqual(TerminalProjects.bestMatch(title: "vim: BLOG (zsh)", among: [blog]), blog)
    }

    func testBestMatchShortNamesNeedWholePathComponent() {
        let ab = DetectedProject(root: "/p/ab", cwd: "/p/ab")
        XCTAssertNil(TerminalProjects.bestMatch(title: "cab", among: [ab]))
        XCTAssertNil(TerminalProjects.bestMatch(title: "ab foo", among: [ab]))
        XCTAssertNil(TerminalProjects.bestMatch(title: "/cab/x", among: [ab]))
        XCTAssertEqual(TerminalProjects.bestMatch(title: "/a/ab/c", among: [ab]), ab)
        XCTAssertEqual(TerminalProjects.bestMatch(title: "~/ab", among: [ab]), ab)
    }

    func testBestMatchPrefersLongestName() {
        let app = DetectedProject(root: "/p/app", cwd: "/p/app")
        let server = DetectedProject(root: "/p/app-server", cwd: "/p/app-server")
        XCTAssertEqual(TerminalProjects.bestMatch(title: "app-server — vim", among: [app, server]), server)
        XCTAssertEqual(TerminalProjects.bestMatch(title: "app — vim", among: [app, server]), app)
    }

    func testVSCodeTitleParsing() {
        let code = "com.microsoft.VSCode"
        XCTAssertEqual(EditorProjects.projectName(fromTitle: "file.swift — Project — Visual Studio Code", bundleID: code), "Project")
        XCTAssertEqual(EditorProjects.projectName(fromTitle: "Project — Visual Studio Code", bundleID: code), "Project")
        XCTAssertEqual(EditorProjects.projectName(fromTitle: "● file.swift — Project — Cursor", bundleID: "com.todesktop.230313mzl4w4u92"), "Project")
        XCTAssertEqual(
            EditorProjects.projectName(fromTitle: "[Extension Development Host] file.ts — Project — Visual Studio Code", bundleID: code),
            "Project"
        )
        XCTAssertEqual(
            EditorProjects.projectName(fromTitle: "a.rs — My App — Visual Studio Code - Insiders", bundleID: "com.microsoft.VSCodeInsiders"),
            "My App"
        )
        XCTAssertEqual(EditorProjects.projectName(fromTitle: "Project — VSCodium", bundleID: "com.vscodium"), "Project")
        XCTAssertEqual(EditorProjects.projectName(fromTitle: "Project — Windsurf", bundleID: "com.exafunction.windsurf"), "Project")
    }

    func testVSCodeTitleParsingIndeterminateCases() {
        let code = "com.microsoft.VSCode"
        XCTAssertNil(EditorProjects.projectName(fromTitle: "", bundleID: code))
        XCTAssertNil(EditorProjects.projectName(fromTitle: "Visual Studio Code", bundleID: code))
        XCTAssertNil(EditorProjects.projectName(fromTitle: "file.swift — Visual Studio Code", bundleID: code))
        XCTAssertNil(EditorProjects.projectName(fromTitle: "Project — Visual Studio Code", bundleID: "com.apple.Terminal"))
    }

    private func makeSupportDirectory(
        appFolder: String,
        windowsState: [String: Any],
        extra: [String: Any] = [:]
    ) throws -> URL {
        let support = URL(fileURLWithPath: base + "/support", isDirectory: true)
        let directory = support.appendingPathComponent(appFolder + "/User/globalStorage", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var root = extra
        root["windowsState"] = windowsState
        let data = try JSONSerialization.data(withJSONObject: root)
        try data.write(to: directory.appendingPathComponent("storage.json"))
        return support
    }

    private func uri(_ path: String) -> String {
        URL(fileURLWithPath: path, isDirectory: true).absoluteString
    }

    func testOpenProjectsReadsOpenedAndLastActiveWindows() throws {
        let alpha = try makeDir(base + "/code/Alpha")
        let beta = try makeDir(base + "/code/My Proj")
        let state: [String: Any] = [
            "lastActiveWindow": ["folder": uri(alpha)],
            "openedWindows": [
                ["folder": uri(alpha)],
                ["folder": uri(beta)],
                ["folder": uri(base + "/code/Missing")],
                ["folder": "vscode-remote://ssh-remote+host/home/me/proj"],
                ["workspace": ["id": "abc", "configPath": uri(base + "/code/x.code-workspace")]],
            ],
        ]
        let support = try makeSupportDirectory(appFolder: "Code", windowsState: state)
        let projects = EditorProjects.openProjects(bundleID: "com.microsoft.VSCode", supportDirectory: support)
        XCTAssertEqual(projects, [
            DetectedProject(root: alpha, cwd: alpha),
            DetectedProject(root: beta, cwd: beta),
        ])
        XCTAssertTrue(beta.contains(" "))
    }

    func testOpenProjectsUsesBundleSpecificSupportFolder() throws {
        let cursorProject = try makeDir(base + "/code/CursorProj")
        let support = try makeSupportDirectory(
            appFolder: "Cursor",
            windowsState: ["openedWindows": [["folder": uri(cursorProject)]]]
        )
        XCTAssertEqual(
            EditorProjects.openProjects(bundleID: "com.todesktop.230313mzl4w4u92", supportDirectory: support).map(\.root),
            [cursorProject]
        )
        XCTAssertEqual(EditorProjects.openProjects(bundleID: "com.microsoft.VSCode", supportDirectory: support), [])
        XCTAssertEqual(EditorProjects.openProjects(bundleID: "com.apple.Terminal", supportDirectory: support), [])
    }

    func testOpenProjectsReturnsEmptyForMissingOrInvalidJSON() throws {
        let support = URL(fileURLWithPath: base + "/support", isDirectory: true)
        XCTAssertEqual(EditorProjects.openProjects(bundleID: "com.microsoft.VSCode", supportDirectory: support), [])
        let directory = support.appendingPathComponent("Code/User/globalStorage", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try "{ not json".write(to: directory.appendingPathComponent("storage.json"), atomically: true, encoding: .utf8)
        XCTAssertEqual(EditorProjects.openProjects(bundleID: "com.microsoft.VSCode", supportDirectory: support), [])
        XCTAssertNil(EditorProjects.resolve(name: "Alpha", bundleID: "com.microsoft.VSCode", supportDirectory: support))
    }

    func testResolveSearchesOpenedThenBackupThenProfileAssociations() throws {
        let opened = try makeDir(base + "/a/Dup")
        let backupDup = try makeDir(base + "/b/Dup")
        let backupOnly = try makeDir(base + "/b/Gamma")
        let profileOnly = try makeDir(base + "/c/Delta")
        let state: [String: Any] = [
            "openedWindows": [
                [
                    "folder": uri(opened),
                    "backupWorkspaces": ["folders": [["folderUri": uri(backupDup)], ["folderUri": uri(backupOnly)]]],
                    "profileAssociations": ["workspaces": [uri(profileOnly): "__default__profile__"]],
                ]
            ],
        ]
        let support = try makeSupportDirectory(appFolder: "Code", windowsState: state)
        let bundle = "com.microsoft.VSCode"
        XCTAssertEqual(EditorProjects.resolve(name: "dup", bundleID: bundle, supportDirectory: support), opened)
        XCTAssertEqual(EditorProjects.resolve(name: "GAMMA", bundleID: bundle, supportDirectory: support), backupOnly)
        XCTAssertEqual(EditorProjects.resolve(name: "Delta", bundleID: bundle, supportDirectory: support), profileOnly)
        XCTAssertNil(EditorProjects.resolve(name: "Nope", bundleID: bundle, supportDirectory: support))
        XCTAssertNil(EditorProjects.resolve(name: "", bundleID: bundle, supportDirectory: support))
    }

    func testResolveReadsTopLevelBackupWorkspacesAndSkipsMissingFolders() throws {
        let backup = try makeDir(base + "/b/Top")
        let support = try makeSupportDirectory(
            appFolder: "Code",
            windowsState: [:],
            extra: [
                "backupWorkspaces": ["folders": [["folderUri": uri(base + "/b/Gone")], ["folderUri": uri(backup)]]]
            ]
        )
        let bundle = "com.microsoft.VSCode"
        XCTAssertEqual(EditorProjects.resolve(name: "top", bundleID: bundle, supportDirectory: support), backup)
        XCTAssertNil(EditorProjects.resolve(name: "Gone", bundleID: bundle, supportDirectory: support))
    }

    func testResolveDecodesPercentEncodedFolderNames() throws {
        let spaced = try makeDir(base + "/code/My Proj")
        let support = try makeSupportDirectory(
            appFolder: "VSCodium",
            windowsState: ["openedWindows": [["folder": uri(spaced)]]]
        )
        XCTAssertTrue(uri(spaced).contains("%20"))
        XCTAssertEqual(EditorProjects.resolve(name: "my proj", bundleID: "com.vscodium", supportDirectory: support), spaced)
    }
}
