import XCTest

/// Which repository an agent is working in, as the git panes of a session
/// started above it offer it under "Not a git repository".
final class AgentWorkFolderTests: XCTestCase {
    /// One transcript line, shaped as Claude Code writes them.
    private func line(_ type: String, cwd: String?, tools: [[String: Any]] = []) -> String {
        var object: [String: Any] = ["type": type, "isSidechain": false]
        if let cwd { object["cwd"] = cwd }
        let content: [[String: Any]] = tools.map { ["type": "tool_use", "name": "Edit", "input": $0] }
        object["message"] = ["role": type, "content": content]
        return String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    private func data(_ lines: [String]) -> Data { Data(lines.joined(separator: "\n").utf8) }

    /// Newest first, each tool call's paths before the shell's folder, each
    /// path once; relative paths and other keys are not paths to look up.
    func testPathsAreNewestFirst() {
        let transcript = data([
            line("user", cwd: "/Users/me/Developer"),
            line("assistant", cwd: "/Users/me/Developer",
                 tools: [["file_path": "/Users/me/Developer/site/index.html"]]),
            line("assistant", cwd: "/Users/me/Developer/app",
                 tools: [["command": "ls"], ["path": "src", "pattern": "x"],
                         ["file_path": "/Users/me/Developer/app/main.swift"]]),
        ])
        XCTAssertEqual(AgentWorkFolder.claudePaths(transcript), [
            "/Users/me/Developer/app/main.swift",
            "/Users/me/Developer/app",
            "/Users/me/Developer/site/index.html",
            "/Users/me/Developer",
        ])
    }

    /// A tail is read from the middle of a line: that line is skipped, the
    /// rest still read.
    func testATornFirstLineIsSkipped() {
        let transcript = Data(("{\"type\":\"assist" + "\n"
            + line("assistant", cwd: "/a/b")).utf8)
        XCTAssertEqual(AgentWorkFolder.claudePaths(transcript), ["/a/b"])
    }

    func testPathsStopAtTheLimit() {
        let transcript = data((0..<50).map { line("assistant", cwd: "/f\($0)") })
        XCTAssertEqual(AgentWorkFolder.claudePaths(transcript, limit: 3).count, 3)
    }

    /// The newest path that is in a repository decides, the session's own
    /// folder above it is passed over, and a folder is asked about once.
    func testTheNewestPathInARepositoryWins() {
        var asked: [String] = []
        let found = AgentWorkFolder.repository(
            among: ["/Users/me/Developer", "/Users/me/Developer/", "/Users/me/Developer/app/x.swift",
                    "/Users/me/Developer/site"],
            checkout: { path in
                asked.append(path)
                return path.hasPrefix("/Users/me/Developer/app") ? "/Users/me/Developer/app"
                    : path.hasPrefix("/Users/me/Developer/site") ? "/Users/me/Developer/site" : nil
            })
        XCTAssertEqual(found, "/Users/me/Developer/app")
        XCTAssertEqual(asked, ["/Users/me/Developer", "/Users/me/Developer/app/x.swift"])
    }

    func testNoRepositoryIsNoSuggestion() {
        XCTAssertNil(AgentWorkFolder.repository(among: ["/tmp", "/Users/me"], checkout: { _ in nil }))
        // A dotfiles repository at ~ holds the session's own folder: the
        // project is the one below it, even when a note in ~ is newer.
        let roots = ["/Users/me/.claude/plans/x.md": "/Users/me", "/Users/me/Developer/app/a.swift": "/Users/me/Developer/app"]
        XCTAssertEqual(AgentWorkFolder.repository(among: ["/Users/me/.claude/plans/x.md", "/Users/me/Developer/app/a.swift"],
                                                  passingOverOneHolding: "/Users/me/Developer",
                                                  checkout: { roots[$0] }), "/Users/me/Developer/app")
    }

    /// Off the disk: a file in a repository's sub-folder is that
    /// repository's, even a file not written yet.
    func testCheckoutRootIsReadOffTheDisk() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("work-folder-\(UUID().uuidString)").resolvingSymlinksInPath()
        defer { try? FileManager.default.removeItem(at: base) }
        let repo = base.appendingPathComponent("app")
        try FileManager.default.createDirectory(at: repo.appendingPathComponent(".git"),
                                                withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: repo.appendingPathComponent("src"),
                                                withIntermediateDirectories: true)
        XCTAssertEqual(AgentWorkFolder.checkoutRoot(containing: repo.appendingPathComponent("src/new.swift").path),
                       GitWorktree.realPath(repo.path))
        XCTAssertNil(AgentWorkFolder.checkoutRoot(containing: base.path))
    }

    func testTitles() {
        let none: (String) -> String? = { _ in nil }
        XCTAssertEqual(AgentWorkFolder.title(of: "/Users/me/Developer/wortel", home: "/Users/me",
                                             repositoryOfWorktree: none), "wortel")
        XCTAssertEqual(AgentWorkFolder.title(of: "/Users/me", home: "/Users/me", repositoryOfWorktree: none), "Home")
        XCTAssertEqual(AgentWorkFolder.title(of: "/srv", home: "/Users/me", repositoryOfWorktree: none), "srv")
        // A worktree is named with its repository, not the folder of
        // worktrees it sits in.
        XCTAssertEqual(AgentWorkFolder.title(of: "/Users/me/.wortel/worktrees/wortel/brave-river",
                                             home: "/Users/me",
                                             repositoryOfWorktree: { _ in "/Users/me/Developer/wortel" }),
                       "wortel/brave-river")
    }
}
