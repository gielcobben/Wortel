import XCTest

/// `sessions.json`: the one file every session depends on. The incident
/// that shaped it, and properties over many generated and damaged files
/// rather than the few shapes somebody thought of.
@MainActor
final class SessionFileTests: XCTestCase {
    private var folder: URL!
    private var url: URL { folder.appendingPathComponent("sessions.json") }

    override func setUp() {
        super.setUp()
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("session-file-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
        super.tearDown()
    }

    private func session(_ name: String) -> PersistedSession {
        PersistedSession(id: UUID(), name: name, title: "", cwd: "/work", selected: false,
                         nameSource: "user", gitPanelVisible: nil)
    }

    // MARK: The incident

    /// 2026-09-29, a launch with no window saved an empty session list: the
    /// app failed before reading the file, and saved its empty state over it
    /// on the way out. A store that has not read the file writes nothing.
    func testIncident20260929NothingIsSavedBeforeTheFileIsRead() throws {
        let original = try JSONEncoder().encode([session("kept")])
        try original.write(to: url)
        let store = SessionStore(url: url)
        store.saveNow([])
        XCTAssertEqual(try Data(contentsOf: url), original)
        _ = store.load()
        store.saveNow([])
        XCTAssertNotEqual(try Data(contentsOf: url), original, "once read, a save goes through")
    }

    /// An unreadable file is set aside before anything can overwrite it, and
    /// a later save leaves the copy alone.
    func testAnUnreadableFileIsSetAsideAndKept() throws {
        let broken = Data("[{\"id\": 1".utf8)
        try broken.write(to: url)
        let store = SessionStore(url: url)
        XCTAssertEqual(store.load().count, 0)
        XCTAssertFalse(store.loadedCleanly)
        store.saveNow([session("new")])
        XCTAssertEqual(try Data(contentsOf: store.asideURL), broken)
    }

    /// A save on the way waits a moment and writes what is current then:
    /// the latest one asked for, once, and not the ones it replaced.
    func testAScheduledSaveWritesTheLatestOnce() throws {
        try JSONEncoder().encode([session("old")]).write(to: url)
        let store = SessionStore(url: url)
        _ = store.load()
        var asked: [String] = []
        store.scheduleSave { asked.append("first"); return [self.session("first")] }
        store.scheduleSave { asked.append("second"); return [self.session("second")] }
        let written = expectation(description: "written")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { written.fulfill() }
        wait(for: [written], timeout: 5)
        XCTAssertEqual(asked, ["second"])
        let saved = try JSONDecoder().decode([PersistedSession].self, from: Data(contentsOf: url))
        XCTAssertEqual(saved.map(\.name), ["second"])
    }

    /// Why a file couldn't be read is kept for the log; a missing one has no why.
    func testOnlyAnUnreadableFileHasAnError() throws {
        XCTAssertNil(SessionStore.read(url).1)
        try Data("not json".utf8).write(to: url)
        XCTAssertNotNil(SessionStore.read(url).1)
    }

    // MARK: Properties

    /// Every field a session has goes out and comes back as it was, but for
    /// the one migration the decoder makes on purpose: a file from before
    /// `lastConversationID` was kept takes the running agent's conversation
    /// for it, the same fact for a session whose agent was alive at quit.
    func testAnySessionComesBackAsItWasSaved() throws {
        for seed in Seeded.seeds {
            var random = Seeded(seed)
            let sessions = (0..<Int.random(in: 0...4, using: &random)).map { _ in Self.random(&random) }
            let once = try JSONEncoder().encode(sessions)
            let back = try JSONDecoder().decode([PersistedSession].self, from: once)
            var expected = try JSONSerialization.jsonObject(with: once) as! [[String: Any]]
            for i in expected.indices where expected[i]["lastConversationID"] == nil {
                expected[i]["lastConversationID"] = expected[i]["runningConversationID"]
            }
            let twice = try JSONSerialization.jsonObject(with: JSONEncoder().encode(back)) as! [[String: Any]]
            XCTAssertEqual(twice as NSArray, expected as NSArray, "seed \(seed)")
        }
    }

    /// A damaged file never takes the app down: it reads as sessions or as
    /// unreadable, whatever was done to it.
    func testADamagedFileReadsAsSessionsOrUnreadable() throws {
        for seed in Seeded.seeds {
            var random = Seeded(seed)
            let sessions = (0..<3).map { _ in Self.random(&random) }
            var data = Array(try JSONEncoder().encode(sessions))
            switch Int.random(in: 0..<3, using: &random) {
            case 0: data = Array(data.prefix(Int.random(in: 0..<data.count, using: &random)))
            case 1:
                for _ in 0..<Int.random(in: 1...8, using: &random) {
                    data[Int.random(in: 0..<data.count, using: &random)] = UInt8.random(in: 0...255, using: &random)
                }
            default: data = random.bytes(max: 256)
            }
            try Data(data).write(to: url)
            switch SessionStore.read(url).0 {
            case .sessions, .unreadable: break
            case .missing: XCTFail("seed \(seed): a file that is there read as missing")
            }
        }
    }

    /// One session a newer or older build wrote differently costs that
    /// session's extras, not the list: a field of a type this build doesn't
    /// expect, or a field it doesn't know, leaves every session readable.
    func testOneOddSessionDoesNotCostTheOthers() throws {
        let optional = ["title", "originCwd", "worktreeBranch", "colour", "gitPanelVisible", "inspectorPane",
                        "sideTabs", "sideColumnWidth", "bottomTabs", "closedTabs", "browserAddresses",
                        "runningAgent", "runningStartedAt", "runningCwd", "portBase", "remindAt", "agentAsleep",
                        "createdAt", "reportedState", "agentPaintedDark"]
        let odd: [Any] = [NSNull(), 42, "text", [1, 2], ["k": "v"], true, 1.5]
        for seed in Seeded.seeds {
            var random = Seeded(seed)
            let sessions = (0..<3).map { _ in Self.random(&random) }
            var list = try JSONSerialization.jsonObject(with: JSONEncoder().encode(sessions)) as! [[String: Any]]
            let victim = Int.random(in: 0..<list.count, using: &random)
            let key = random.chance(0.2) ? "unknownField\(seed)" : random.pick(optional)
            list[victim][key] = random.pick(odd)
            try JSONSerialization.data(withJSONObject: list).write(to: url)
            guard case .sessions(let read) = SessionStore.read(url).0 else {
                XCTFail("seed \(seed): \(key) = \(list[victim][key]!) made the whole file unreadable")
                continue
            }
            XCTAssertEqual(read.map(\.id), sessions.map(\.id), "seed \(seed)")
        }
    }

    // MARK: Generating sessions

    static func random(_ r: inout Seeded) -> PersistedSession {
        let tabs = ["terminal", "git", "history", "files", "preview", "browser"]
        let agents = ["claude", "codex", "pi", "opencode"]
        return PersistedSession(
            id: UUID(), name: r.text(), title: r.text(), cwd: r.maybe { $0.text() },
            originCwd: r.maybe { $0.text() }, selected: r.chance(0.3),
            nameSource: r.pick(["user", "agent", "prompt", "placeholder", r.text(max: 6)]),
            worktreeBranch: r.maybe { $0.text() }, colour: r.maybe { $0.pick(["red", "green", "blue", "x"]) },
            windowID: r.maybe { _ in UUID() }, gitPanelVisible: r.maybe { $0.chance(0.5) },
            inspectorPane: r.maybe { $0.pick(tabs) },
            sideTabs: r.maybe { r in (0..<3).map { _ in r.pick(tabs) } }, activeSideTab: r.maybe { $0.pick(tabs) },
            sideColumnWidth: r.maybe { Double(Int.random(in: 100...900, using: &$0)) },
            bottomTabs: r.maybe { r in [r.pick(tabs)] }, activeBottomTab: r.maybe { $0.pick(tabs) },
            bottomVisible: r.maybe { $0.chance(0.5) }, closedTabs: r.maybe { r in [r.pick(tabs)] },
            mainTabs: r.maybe { r in [r.pick(tabs)] }, activeMainTab: r.maybe { $0.pick(tabs) },
            sideColumnLeading: r.maybe { $0.chance(0.5) },
            browserAddresses: r.maybe { r in [UUID().uuidString: "https://example.com/" + r.text()] },
            gitCheckout: r.maybe { $0.text() }, panesFolder: r.maybe { $0.text() },
            tabHabits: r.maybe { r in [r.pick(tabs): r.pick(["side", "main"])] },
            runningAgent: r.maybe { $0.pick(agents) }, runningModel: r.maybe { $0.text(max: 8) },
            runningArgv: r.maybe { $0.text() }, runningConversationID: r.maybe { _ in UUID().uuidString },
            runningStartedAt: r.maybe { $0.date() }, runningCwd: r.maybe { "/" + $0.text() },
            lastConversationID: r.maybe { _ in UUID().uuidString },
            portBase: r.maybe { Int.random(in: 20000...60000, using: &$0) }, remindAt: r.maybe { $0.date() },
            agentAsleep: r.maybe { $0.pick(["waiting", "finished"]) }, lastTypedAt: r.maybe { $0.date() },
            createdAt: r.maybe { $0.date() }, lastSentAt: r.maybe { $0.date() },
            reportedState: r.maybe { $0.pick(["idle", "working", "blocked"]) },
            agentPaintedDark: r.maybe { $0.chance(0.5) })
    }
}
