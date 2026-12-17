import XCTest

/// Exact conversations for Pi and Codex, against folders laid out the way
/// each agent lays them out (checked against Pi's `session-manager.js` and a
/// real Codex 0.142 rollout on 2026-10-07).
///
/// Every failure here is silent in the app: a session resumes into "the
/// latest conversation in this folder", which is right until two sessions run
/// the same agent in one folder.
final class AgentConversationTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("agentconv-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private let cwd = "/Users/someone/Developer/app"
    private let a = "01a083f5-a13c-7b70-b215-1593799518d0"
    private let b = "019f135f-fada-7d42-a92f-5d96b6fc16f8"

    private func iso(_ text: String) -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: text)!
    }

    // MARK: - Pi

    func testPiDirectoryNameMatchesPi() {
        XCTAssertEqual(AgentConversation.Pi.directoryName(cwd: "/Users/someone/Developer/app"),
                       "--Users-someone-Developer-app--")
        // A path segment that already starts with a dash keeps it, which is
        // where Pi's doubled dashes come from.
        XCTAssertEqual(AgentConversation.Pi.directoryName(cwd: "/x/-Users-y/z:w"), "--x--Users-y-z-w--")
    }

    func testPiFileNameGivesIdAndStart() throws {
        let parsed = try XCTUnwrap(AgentConversation.Pi.parse(fileName: "2026-09-09T02-18-28-028Z_\(a)"))
        XCTAssertEqual(parsed.id, a)
        XCTAssertEqual(parsed.started, iso("2026-09-09T02:18:28.028Z"))
        XCTAssertNil(AgentConversation.Pi.parse(fileName: "notes"))
    }

    private func makePi(_ stamp: String, _ id: String) throws {
        let dir = root.appendingPathComponent(AgentConversation.Pi.directoryName(cwd: cwd))
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("{}\n".utf8).write(to: dir.appendingPathComponent("\(stamp)_\(id).jsonl"))
    }

    /// Two Pi sessions in one folder: each is found by when it started, not by
    /// which one was touched last.
    func testPiConversationIsFoundByStartTime() throws {
        try makePi("2026-10-07T13-00-00-100Z", a)
        try makePi("2026-10-07T13-05-00-100Z", b)
        let pi = AgentConversation.Pi.self
        XCTAssertEqual(pi.started(near: iso("2026-10-07T13:00:02.000Z"), cwd: cwd, root: root), a)
        XCTAssertEqual(pi.started(near: iso("2026-10-07T13:04:59.000Z"), cwd: cwd, root: root), b)
        // Started between the two and far from both: no claim.
        XCTAssertNil(pi.started(near: iso("2026-10-07T13:02:30.000Z"), cwd: cwd, root: root))
    }

    func testPiCommandLineNamesTheConversation() throws {
        try makePi("2026-10-07T13-00-00-100Z", a)
        let pi = AgentConversation.Pi.self
        XCTAssertEqual(pi.target(argv: "pi --session \(a)", cwd: cwd, root: root), a)
        XCTAssertEqual(pi.target(argv: "pi --session-id \(a)", cwd: cwd, root: root), a)
        XCTAssertEqual(pi.target(argv: "pi --session /x/2026-10-07T13-00-00-100Z_\(a).jsonl",
                                 cwd: cwd, root: root), a)
        // A partial id, resolved against the folder only when unambiguous.
        XCTAssertEqual(pi.target(argv: "pi --session 01a083f5", cwd: cwd, root: root), a)
        XCTAssertNil(pi.target(argv: "pi -c", cwd: cwd, root: root))
        XCTAssertTrue(pi.continuesLatest(argv: "pi -c"))
    }

    // MARK: - Pi: which file a turn wrote

    private let c = "01a083f6-0000-7000-8000-00000000000c"
    private let n = "01a083f7-0000-7000-8000-00000000000e"

    private func stamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    /// A Pi session file as Pi writes it: its header, then a user message
    /// and an answer at `turnAt`, named for `started`, in `dir`, last
    /// written at `turnAt`.
    @discardableResult
    private func writePi(_ id: String, started: Date, turnAt: Date, cwd: String? = nil,
                         in dir: URL? = nil) throws -> URL {
        let dir = dir ?? root.appendingPathComponent(".pi/agent/sessions/" + AgentConversation.Pi.directoryName(cwd: self.cwd))
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let lines = [
            #"{"type":"session","version":3,"id":"\#(id)","timestamp":"\#(stamp(started))","cwd":"\#(cwd ?? self.cwd)"}"#,
            #"{"type":"message","id":"u","timestamp":"\#(stamp(turnAt))","message":{"role":"user","content":"Go"}}"#,
            #"{"type":"message","id":"a","timestamp":"\#(stamp(turnAt))","message":{"role":"assistant","content":[{"type":"text","text":"Answer of \#(id)"}],"stopReason":"stop"}}"#,
        ]
        let name = stamp(started).replacingOccurrences(of: ":", with: "-").replacingOccurrences(of: ".", with: "-")
        let url = dir.appendingPathComponent("\(name)_\(id).jsonl")
        try Data(lines.joined(separator: "\n").utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: turnAt], ofItemAtPath: url.path)
        return url
    }

    /// Pi's places for this test's home folder, with no settings and no
    /// environment unless given.
    private func piPlaces(argv: String? = "pi", environment: [String: String] = [:]) -> [AgentConversation.Pi.Place] {
        AgentConversation.Pi.places(cwd: cwd, argv: argv, environment: environment, home: root)
    }

    private func piTurn(exact: String?, others: Set<String> = [], since: Date,
                        places: [AgentConversation.Pi.Place]? = nil) -> String? {
        AgentConversation.Pi.turn(exact: exact, cwd: cwd, since: since, others: others, places: places ?? piPlaces())
            .flatMap { AgentConversation.Pi.parse(fileName: $0.file.deletingPathExtension().lastPathComponent)?.id }
    }

    /// `/new` inside Pi: the session's own conversation, found by when Pi
    /// started, has nothing from this turn; the new file has, and is it.
    func testAPiNewMidSessionIsFollowedToTheNewFile() throws {
        let now = Date()
        let piStarted = now.addingTimeInterval(-600)
        try writePi(a, started: piStarted, turnAt: now.addingTimeInterval(-300))
        try writePi(n, started: now.addingTimeInterval(-30), turnAt: now.addingTimeInterval(-5))
        let places = piPlaces()
        XCTAssertTrue(AgentConversation.Pi.isExact(a, argv: "pi", startedAt: piStarted, cwd: cwd, places: places))
        let since = now.addingTimeInterval(-20)
        XCTAssertEqual(piTurn(exact: a, since: since), n)
        let current = AgentConversation.Pi.current(known: a, exact: true, cwd: cwd, since: since, others: [], places: places)
        XCTAssertEqual(current?.lastPathComponent.hasSuffix("_\(n).jsonl"), true)
        // Before any turn since the `/new`, what it knows is all there is.
        XCTAssertEqual(AgentConversation.Pi.current(known: a, exact: true, cwd: cwd, since: nil, others: [], places: places)?
            .lastPathComponent.hasSuffix("_\(a).jsonl"), true)
    }

    /// `/resume` of an older conversation inside Pi: Pi appends to it where
    /// it is, so it is the file written this turn, however old its name.
    func testAPiResumeOfAnOlderConversationIsFound() throws {
        let now = Date()
        try writePi(a, started: now.addingTimeInterval(-600), turnAt: now.addingTimeInterval(-300))
        try writePi(b, started: now.addingTimeInterval(-40 * 86_400), turnAt: now.addingTimeInterval(-3))
        XCTAssertEqual(piTurn(exact: a, since: now.addingTimeInterval(-20)), b)
    }

    /// `pi -r` (Pi's picker) names no conversation: the one written this
    /// turn is found with no id at all.
    func testAPiPickedWithResumeIsFound() throws {
        let now = Date()
        try writePi(b, started: now.addingTimeInterval(-86_400), turnAt: now.addingTimeInterval(-3))
        try writePi(a, started: now.addingTimeInterval(-7200), turnAt: now.addingTimeInterval(-3600))
        XCTAssertFalse(AgentConversation.Pi.isExact(b, argv: "pi -r", startedAt: now.addingTimeInterval(-60),
                                                    cwd: cwd, places: piPlaces()))
        XCTAssertEqual(piTurn(exact: nil, since: now.addingTimeInterval(-20)), b)
        XCTAssertNil(piTurn(exact: nil, since: now), "nothing written since: no turn")
    }

    /// Two Pi sessions in one folder, one started with `-c`: what `-c`
    /// guessed (the folder's newest) was the other session's. The guess is
    /// not exact and the other session is in it, so this session's answer
    /// comes from the file its own turn wrote; the other, whose conversation
    /// Pi started when it did, keeps its own.
    func testPiContinueWithTwoSessionsInOneFolder() throws {
        let now = Date()
        let otherStarted = now.addingTimeInterval(-900)
        try writePi(b, started: otherStarted, turnAt: now.addingTimeInterval(-2))       // the other session's
        try writePi(a, started: now.addingTimeInterval(-86_400), turnAt: now.addingTimeInterval(-4))  // continued by -c
        let places = piPlaces(argv: "pi -c")
        XCTAssertFalse(AgentConversation.Pi.isExact(b, argv: "pi -c", startedAt: now.addingTimeInterval(-120),
                                                    cwd: cwd, places: places))
        let since = now.addingTimeInterval(-30)
        // This session (`-c`), which guessed `b`: `b` is the other's.
        let mine = AgentConversation.Pi.current(known: b, exact: false, cwd: cwd, since: since, others: [b], places: places)
        XCTAssertEqual(mine?.lastPathComponent.hasSuffix("_\(a).jsonl"), true)
        // The other session, started plainly: its conversation is exact.
        XCTAssertTrue(AgentConversation.Pi.isExact(b, argv: "pi", startedAt: otherStarted, cwd: cwd, places: places))
        XCTAssertEqual(piTurn(exact: b, others: [b], since: since), b)
        // Two files written this turn and none this session's by evidence:
        // nothing, rather than the other session's words.
        XCTAssertNil(piTurn(exact: nil, since: since))
    }

    /// A session folder set by the person: `--session-dir`, then
    /// `PI_CODING_AGENT_SESSION_DIR`, then `sessionDir` in the project's
    /// settings over the agent dir's; and `PI_CODING_AGENT_DIR` moves the
    /// agent dir. A set folder holds every project's files: only this
    /// folder's count.
    func testACustomPiFolderIsLookedIn() throws {
        let pi = AgentConversation.Pi.self
        let flag = piPlaces(argv: "pi --session-dir /tmp/pi-flag", environment: ["PI_CODING_AGENT_SESSION_DIR": "/tmp/pi-env"])
        XCTAssertEqual(flag.map(\.directory.path), ["/tmp/pi-flag", root.path + "/.pi/agent/sessions/" + pi.directoryName(cwd: cwd)])
        XCTAssertEqual(flag.map(\.shared), [true, false])
        XCTAssertEqual(piPlaces(environment: ["PI_CODING_AGENT_SESSION_DIR": "~/pi-env"]).first?.directory.path,
                       root.path + "/pi-env")
        XCTAssertEqual(piPlaces(argv: "pi --session-dir .pi/sessions").first?.directory.path, cwd + "/.pi/sessions",
                       "relative to Pi's own folder")
        let agentDir = root.appendingPathComponent("agent-dir")
        let moved = piPlaces(environment: ["PI_CODING_AGENT_DIR": agentDir.path])
        XCTAssertEqual(moved.map(\.directory.path), [agentDir.path + "/sessions/" + pi.directoryName(cwd: cwd)])
        XCTAssertEqual(moved.map(\.shared), [false])
        try FileManager.default.createDirectory(at: root.appendingPathComponent(".pi/agent"), withIntermediateDirectories: true)
        try Data(#"{"sessionDir": "~/all-sessions"}"#.utf8).write(to: root.appendingPathComponent(".pi/agent/settings.json"))
        let shared = root.appendingPathComponent("all-sessions")
        XCTAssertEqual(piPlaces().first?.directory.path, shared.path)
        XCTAssertEqual(piPlaces().first?.shared, true)
        XCTAssertEqual(pi.sessionDirFlag("pi --session-dir=x"), "x")

        let now = Date()
        try writePi(c, started: now.addingTimeInterval(-60), turnAt: now.addingTimeInterval(-2), cwd: "/elsewhere", in: shared)
        XCTAssertNil(piTurn(exact: nil, since: now.addingTimeInterval(-30)), "another project's file in the shared folder")
        try writePi(n, started: now.addingTimeInterval(-60), turnAt: now.addingTimeInterval(-3), in: shared)
        XCTAssertEqual(piTurn(exact: nil, since: now.addingTimeInterval(-30)), n)
        XCTAssertNotNil(pi.file(id: n, cwd: cwd, in: piPlaces()))
        XCTAssertNil(pi.file(id: c, cwd: cwd, in: piPlaces()))
    }

    /// Two Pi sessions in one folder, B moved by `/new` to a file no
    /// session's known id names. A's turn wrote nothing of its own (a
    /// `/new` not yet written, an extension's command): B's file is B's,
    /// by the file B's turns were last found in, and never A's answer.
    func testAnotherPiSessionsNewFileIsNeverThisOnes() throws {
        let now = Date()
        try writePi(a, started: now.addingTimeInterval(-600), turnAt: now.addingTimeInterval(-300))
        try writePi(b, started: now.addingTimeInterval(-590), turnAt: now.addingTimeInterval(-290))
        try writePi(n, started: now.addingTimeInterval(-30), turnAt: now.addingTimeInterval(-5))
        let since = now.addingTimeInterval(-20)
        XCTAssertEqual(piTurn(exact: a, others: [b], since: since), n,
                       "what A would take with only the ids sessions started with")
        XCTAssertNil(piTurn(exact: a, others: [b, n], since: since))
        XCTAssertEqual(piTurn(exact: b, others: [a], since: since), n, "B's own read finds it")
    }

    /// A file found by folder is a turn's only if the turn began in it: a
    /// user's message since the turn began. One only answered into since,
    /// or written by an extension, began elsewhere.
    func testAPiFileWithNoMessageOfTheUsersSinceIsNotTheTurns() throws {
        let now = Date()
        let url = try writePi(n, started: now.addingTimeInterval(-600), turnAt: now.addingTimeInterval(-300))
        let handle = try FileHandle(forWritingTo: url)
        handle.seekToEndOfFile()
        handle.write(Data(("\n" + #"{"type":"message","id":"x","timestamp":"\#(stamp(now.addingTimeInterval(-5)))","message":{"role":"assistant","content":[{"type":"text","text":"Late"}],"stopReason":"stop"}}"#).utf8))
        try handle.close()
        XCTAssertNil(piTurn(exact: nil, since: now.addingTimeInterval(-20)))
        XCTAssertEqual(piTurn(exact: nil, since: now.addingTimeInterval(-400)), n)
    }

    /// A model or name change is no turn: only messages are.
    func testPiBookkeepingIsNoTurn() throws {
        let now = Date()
        let url = try writePi(a, started: now.addingTimeInterval(-600), turnAt: now.addingTimeInterval(-300))
        let handle = try FileHandle(forWritingTo: url)
        handle.seekToEndOfFile()
        handle.write(Data(("\n" + #"{"type":"model_change","id":"m","timestamp":"\#(stamp(now))","provider":"x","modelId":"y"}"#).utf8))
        try handle.close()
        XCTAssertNil(piTurn(exact: a, since: now.addingTimeInterval(-20)))
    }

    // MARK: - Codex

    private func makeCodex(day: String, stamp: String, id: String, cwd: String) throws {
        let dir = root.appendingPathComponent(day)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let meta = #"{"timestamp":"x","type":"session_meta","payload":{"id":"\#(id)","cwd":"\#(cwd)","base_instructions":"…"}}"#
        try Data((meta + "\n{\"type\":\"event\"}\n").utf8)
            .write(to: dir.appendingPathComponent("rollout-\(stamp)-\(id).jsonl"))
    }

    private func local(_ text: String) -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd'T'HH-mm-ss"
        return formatter.date(from: text)!
    }

    func testCodexFileNameGivesIdAndLocalStart() throws {
        let parsed = try XCTUnwrap(AgentConversation.Codex.parse(
            fileName: "rollout-2026-06-29T08-34-45-\(b)"))
        XCTAssertEqual(parsed.id, b)
        XCTAssertEqual(parsed.started, local("2026-06-29T08-34-45"))
    }

    /// Codex keeps every folder's conversations in one tree by day, so the
    /// folder is read from each candidate's first line.
    func testCodexConversationIsFoundByStartTimeAndFolder() throws {
        try makeCodex(day: "2026/10/07", stamp: "2026-10-07T13-00-00", id: a, cwd: "/elsewhere")
        try makeCodex(day: "2026/10/07", stamp: "2026-10-07T13-00-01", id: b, cwd: cwd)
        let found = AgentConversation.Codex.started(
            near: local("2026-10-07T13-00-00"), cwd: cwd, root: root)
        XCTAssertEqual(found, b, "the same start in another folder must not win")
    }

    func testCodexCommandLine() {
        let codex = AgentConversation.Codex.self
        XCTAssertEqual(codex.target(argv: "codex resume \(b)"), b)
        XCTAssertEqual(codex.target(argv: "codex exec resume \(b) fix it"), b)
        XCTAssertNil(codex.target(argv: "codex resume --last"))
        XCTAssertNil(codex.target(argv: "codex"))
        XCTAssertTrue(codex.resumesLatest(argv: "codex resume --last"))
    }

    /// A Codex id is a UUIDv7: its first 48 bits date it, which is how a
    /// remembered id is checked without walking the whole tree.
    func testCodexIdDatesItself() throws {
        let date = try XCTUnwrap(AgentConversation.Codex.uuidV7Date(b))
        XCTAssertEqual(date.timeIntervalSince1970, 1_782_736_485.082, accuracy: 0.001)
        XCTAssertNil(AgentConversation.Codex.uuidV7Date("39027937-053d-49f7-ae3b-1eb98a87a811"))
    }

    /// A rollout made at `made` (its id dates it, as Codex's do), holding
    /// one turn line stamped `turnAt`.
    @discardableResult
    private func makeCodexRollout(made: Date, cwd: String, turnAt: Date) throws -> String {
        let millis = UInt64(made.timeIntervalSince1970 * 1000)
        let hex = String(format: "%012llx", millis)
        let id = "\(hex.prefix(8))-\(hex.dropFirst(8))-7000-8000-000000000000"
        let c = Calendar.current.dateComponents([.year, .month, .day], from: made)
        let dir = root.appendingPathComponent(String(format: "%04d/%02d/%02d", c.year!, c.month!, c.day!))
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter().string(from: turnAt)
        let lines = [
            #"{"timestamp":"\#(stamp)","type":"session_meta","payload":{"id":"\#(id)","cwd":"\#(cwd)"}}"#,
            #"{"timestamp":"\#(stamp)","type":"event_msg","payload":{"type":"task_started"}}"#,
        ]
        let name = DateFormatter()
        name.locale = Locale(identifier: "en_US_POSIX")
        name.timeZone = .current
        name.dateFormat = "yyyy-MM-dd'T'HH-mm-ss"
        try Data(lines.joined(separator: "\n").utf8)
            .write(to: dir.appendingPathComponent("rollout-\(name.string(from: made))-\(id).jsonl"))
        return id
    }

    // MARK: - The last sign of being in a conversation

    /// What ending an agent to bring it back goes by: text typed after the
    /// last sign of it being in the conversation Wortel knows may have moved
    /// it to another (`/new`), and then the wrong one would come back.
    func testCodexWasLastSeenInAConversationWhenItsFileWasWritten() throws {
        let made = Date(timeIntervalSinceNow: -3600)
        let id = try makeCodexRollout(made: made, cwd: cwd, turnAt: made)
        let file = try XCTUnwrap(AgentConversation.Codex.file(id: id, root: root))
        let written = Date(timeIntervalSinceNow: -600)
        try FileManager.default.setAttributes([.modificationDate: written], ofItemAtPath: file.path)
        let seen = try XCTUnwrap(AgentConversation.lastSeenIn(
            agent: "codex", id: id, cwd: cwd, argv: "codex", startedAt: made, codexRoot: root))
        XCTAssertEqual(seen.timeIntervalSince(written), 0, accuracy: 1)
    }

    /// Resumed by name and not written to since: its start is the sign.
    func testOrWhenItWasStartedByName() throws {
        let made = Date(timeIntervalSinceNow: -86_400)
        let id = try makeCodexRollout(made: made, cwd: cwd, turnAt: made)
        let file = try XCTUnwrap(AgentConversation.Codex.file(id: id, root: root))
        try FileManager.default.setAttributes([.modificationDate: made], ofItemAtPath: file.path)
        let started = Date(timeIntervalSinceNow: -60)
        XCTAssertEqual(AgentConversation.lastSeenIn(
            agent: "codex", id: id, cwd: cwd, argv: "codex resume \(id)", startedAt: started,
            codexRoot: root), started)
        // Started plainly, the old write is all there is.
        let plain = try XCTUnwrap(AgentConversation.lastSeenIn(
            agent: "codex", id: id, cwd: cwd, argv: "codex", startedAt: started, codexRoot: root))
        XCTAssertEqual(plain.timeIntervalSince(made), 0, accuracy: 1)
        // Named another conversation: no sign of this one from the start.
        let other = try XCTUnwrap(AgentConversation.lastSeenIn(
            agent: "codex", id: id, cwd: cwd, argv: "codex resume \(b)", startedAt: started, codexRoot: root))
        XCTAssertEqual(other.timeIntervalSince(made), 0, accuracy: 1)
    }

    func testNoFileAndNoNameIsNoSign() {
        XCTAssertNil(AgentConversation.lastSeenIn(agent: "codex", id: b, cwd: cwd, argv: "codex",
                                                  startedAt: Date(), codexRoot: root))
        XCTAssertNil(AgentConversation.lastSeenIn(agent: "claude", id: b, cwd: cwd, argv: "claude",
                                                  startedAt: Date(), codexRoot: root))
    }

    private func reading(_ id: String?, cwd: String? = nil, others: Set<String> = [],
                         since: Date) -> String {
        switch AgentConversation.Codex.turnReading(conversation: id, cwd: cwd ?? self.cwd, since: since,
                                                   others: others, root: root) {
        case .turn: return "turn"
        case .noTurn: return "noTurn"
        case .unknown: return "unknown"
        }
    }

    /// The id a session knows can be one Codex has left (`/new`, `/resume`
    /// inside it): a turn written since in another conversation of the folder
    /// is still its turn, unless another session owns that conversation.
    func testACodexTurnIsLookedForInTheFoldersOtherRolloutsToo() throws {
        let now = Date()
        let since = now.addingTimeInterval(-60)
        let old = try makeCodexRollout(made: now.addingTimeInterval(-3600), cwd: cwd,
                                       turnAt: now.addingTimeInterval(-3600))
        XCTAssertEqual(reading(old, since: since), "noTurn")
        try makeCodexRollout(made: now.addingTimeInterval(-10), cwd: "/elsewhere", turnAt: now)
        XCTAssertEqual(reading(old, since: since), "noTurn", "another folder's turn is not this session's")
        let moved = try makeCodexRollout(made: now.addingTimeInterval(-5), cwd: cwd, turnAt: now)
        XCTAssertEqual(reading(old, since: since), "turn")
        XCTAssertEqual(reading(old, others: [moved.uppercased()], since: since), "noTurn",
                       "a conversation another session is in answers only for that session")
    }

    /// A conversation made weeks ago and resumed is appended to in the day
    /// folder it was made in, which is where a session with no known id finds it.
    func testAnOldResumedConversationIsFound() throws {
        let now = Date()
        try makeCodexRollout(made: now.addingTimeInterval(-40 * 86_400), cwd: cwd, turnAt: now)
        XCTAssertEqual(reading(nil, since: now.addingTimeInterval(-60)), "turn")
    }

    /// A session that knows its conversation but can't read it gets no verdict,
    /// whatever else the folder holds; one with no conversation and nothing
    /// written has taken no turn (Codex writes the rollout at the first prompt).
    func testCodexWithoutAReadableRollout() throws {
        let now = Date()
        let since = now.addingTimeInterval(-60)
        try makeCodexRollout(made: now.addingTimeInterval(-3600), cwd: cwd,
                             turnAt: now.addingTimeInterval(-3600))
        XCTAssertEqual(reading("39027937-053d-49f7-ae3b-1eb98a87a811", since: since), "unknown",
                       "a v4 id has no day folder to be found in")
        XCTAssertEqual(reading(a, since: since), "unknown")
        XCTAssertEqual(reading(nil, since: since), "noTurn")
        XCTAssertEqual(reading(nil, cwd: "/nowhere", since: since), "noTurn")
    }

    // MARK: - Gemini CLI (0.73.0, 2026-12-14)

    private let g1 = "f8f7aed0-7362-4264-a53a-a5f09d61abcc"
    private let g2 = "80bd135b-9bac-4671-a895-986bd1d190d7"

    /// A Gemini home with a project's chats folder and `projects.json`, the
    /// way a run of Gemini CLI 0.73.0 laid them out.
    private func geminiHome(cwd: String, project: String = "app") throws -> URL {
        let home = root.appendingPathComponent("gemini-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: home.appendingPathComponent("tmp/\(project)/chats"), withIntermediateDirectories: true)
        let projects = try JSONSerialization.data(withJSONObject: ["projects": [cwd: project]])
        try projects.write(to: home.appendingPathComponent("projects.json"))
        return home
    }

    /// A chat as Gemini CLI writes it: the header, the context message it
    /// sets up, and, when something was typed, that message and the answer.
    @discardableResult
    private func writeGemini(_ home: URL, id: String, started: String, typed: Bool = true,
                             project: String = "app", kind: String = "main") throws -> URL {
        var lines = [
            #"{"sessionId":"\#(id)","projectHash":"577e","startTime":"\#(started)","lastUpdated":"\#(started)","kind":"\#(kind)"}"#,
            #"{"id":"d04923","timestamp":"\#(started)","type":"user","content":[{"text":"<session_context>\nThis is the Gemini CLI."}]}"#,
            #"{"$set":{"lastUpdated":"\#(started)"}}"#,
        ]
        if typed {
            lines.append(#"{"id":"a1","timestamp":"\#(started)","type":"user","content":[{"text":"say pong"}]}"#)
            lines.append(#"{"id":"a2","timestamp":"\#(started)","type":"gemini","content":"pong"}"#)
        }
        let url = home.appendingPathComponent("tmp/\(project)/chats/session-2026-12-14T22-41-\(id.prefix(8)).jsonl")
        try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// Wortel's `--session-id`, or a resume the person typed, names it.
    func testGeminiCommandLineNamesTheConversation() {
        typealias G = AgentConversation.Gemini
        XCTAssertEqual(G.target(argv: "gemini --session-id \(g1)"), g1)
        XCTAssertEqual(G.target(argv: "gemini --resume \(g1) -y"), g1)
        XCTAssertEqual(G.target(argv: "gemini -r \(g1.uppercased())"), g1)
        XCTAssertEqual(G.target(argv: "gemini --session-id=\(g1)"), g1)
        // An index or `latest` names none, and `latest` is the folder's latest.
        XCTAssertNil(G.target(argv: "gemini --resume 3"))
        XCTAssertNil(G.target(argv: "gemini --resume latest"))
        XCTAssertNil(G.target(argv: "gemini"))
        XCTAssertTrue(G.resumesLatest(argv: "gemini --resume latest"))
        XCTAssertTrue(G.resumesLatest(argv: "gemini --resume"))
        XCTAssertTrue(G.resumesLatest(argv: "gemini -r -y"))
        XCTAssertFalse(G.resumesLatest(argv: "gemini --resume 3"))
        XCTAssertFalse(G.resumesLatest(argv: "gemini"))
    }

    /// Two Gemini CLIs in one folder, found by the start in each file's
    /// first line, nearest first, and not a file started a minute away.
    func testGeminiConversationIsFoundByStartTime() throws {
        let home = try geminiHome(cwd: cwd)
        try writeGemini(home, id: g1, started: "2026-12-14T22:41:02.359Z")
        try writeGemini(home, id: g2, started: "2026-12-14T22:45:30.000Z")
        typealias G = AgentConversation.Gemini
        XCTAssertEqual(G.started(near: iso("2026-12-14T22:41:00.600Z"), cwd: cwd, home: home), g1)
        XCTAssertEqual(G.started(near: iso("2026-12-14T22:45:28.700Z"), cwd: cwd, home: home), g2)
        XCTAssertNil(G.started(near: iso("2026-12-14T22:43:00.000Z"), cwd: cwd, home: home))
        XCTAssertNil(G.started(near: iso("2026-12-14T22:41:00.600Z"), cwd: "/elsewhere", home: home))
        XCTAssertEqual(G.conversations(cwd: cwd, home: home).count, 2)
    }

    /// A conversation that is resumable has something typed in it: a chat
    /// that only holds the context (a Gemini CLI killed before a prompt) is
    /// refused by `--resume`, and a fresh start is right for it.
    func testGeminiChatWithNothingTypedCannotBeResumed() throws {
        let home = try geminiHome(cwd: cwd)
        try writeGemini(home, id: g1, started: "2026-12-14T22:41:02.359Z", typed: true)
        try writeGemini(home, id: g2, started: "2026-12-14T22:45:30.000Z", typed: false)
        typealias G = AgentConversation.Gemini
        XCTAssertTrue(G.exists(id: g1, cwd: cwd, home: home))
        XCTAssertFalse(G.exists(id: g2, cwd: cwd, home: home))
        XCTAssertFalse(G.exists(id: "00000000-0000-4000-8000-000000000001", cwd: cwd, home: home))
        XCTAssertFalse(G.exists(id: g1, cwd: "/elsewhere", home: home))
        // A prompt cut off by the end of what is read still counts.
        XCTAssertTrue(G.hasPrompt(Data(#"{"type":"user","content":[{"text":"say po"#.utf8)))
        XCTAssertFalse(G.hasPrompt(Data()))
        // A slash command or a question mark is no prompt to Gemini CLI either.
        XCTAssertFalse(G.hasPrompt(Data(#"{"type":"user","content":[{"text":"/help"}]}"#.utf8)))
        XCTAssertFalse(G.hasPrompt(Data(#"{"type":"user","content":[{"text":"?"}]}"#.utf8)))
        XCTAssertTrue(G.hasPrompt(Data(#"{"type":"user","content":[{"text":" say pong"}]}"#.utf8)))
    }

    /// A subagent's chat (a folder of its own) and a file that isn't a
    /// session are not the folder's conversations.
    func testGeminiSubagentChatsAreNotTheFoldersConversations() throws {
        let home = try geminiHome(cwd: cwd)
        try writeGemini(home, id: g1, started: "2026-12-14T22:41:02.359Z")
        try writeGemini(home, id: g2, started: "2026-12-14T22:41:03.000Z", kind: "subagent")
        try Data("x".utf8).write(to: home.appendingPathComponent("tmp/app/chats/notes.jsonl"))
        XCTAssertEqual(AgentConversation.Gemini.conversations(cwd: cwd, home: home).map(\.id), [g1])
    }

    /// The project's folder is named by `projects.json`, with the path as the
    /// shell has it or as the agent resolved it.
    func testGeminiProjectFolderIsLookedUpByResolvedPath() throws {
        // A real folder, whose path under /var is /private/var as Gemini CLI records it.
        let folder = root.appendingPathComponent("geminiproj", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let home = try geminiHome(cwd: AgentConversation.resolved(folder.path), project: "geminiproj")
        try writeGemini(home, id: g1, started: "2026-12-14T22:41:02.359Z", project: "geminiproj")
        XCTAssertNotEqual(folder.path, AgentConversation.resolved(folder.path))
        XCTAssertEqual(AgentConversation.Gemini.conversations(cwd: folder.path, home: home).map(\.id), [g1])
        XCTAssertEqual(AgentConversation.Gemini.latest(cwd: folder.path, home: home), g1)
        XCTAssertNil(AgentConversation.Gemini.chats(cwd: cwd, home: home))
    }

    func testGeminiResumeWords() {
        XCTAssertEqual(AgentConversation.resumeWords(agent: "gemini", id: g1), ["--resume", g1])
        // An index would be Gemini CLI's list position, not a conversation.
        XCTAssertNil(AgentConversation.resumeWords(agent: "gemini", id: "3"))
        XCTAssertTrue(AgentConversation.exact.contains("gemini"))
        XCTAssertEqual(
            AgentResumeStore.resumeCommand(
                for: AgentMarker(agent: "gemini", model: nil, cwd: nil, argv: "gemini --session-id \(g2) -y",
                                 shellPID: nil, startedAt: nil), knownConversationID: g1),
            "gemini --resume \(g1)")
        XCTAssertEqual(
            AgentResumeStore.resumeCommand(
                for: AgentMarker(agent: "gemini", model: nil, cwd: nil, argv: "gemini", shellPID: nil, startedAt: nil),
                knownConversationID: nil),
            "gemini --resume")
    }

    /// A pinned session that was never typed into starts afresh, as its
    /// line without the id, rather than resuming the folder's latest.
    func testAPinnedGeminiNothingWasTypedInStartsAfresh() throws {
        let home = try geminiHome(cwd: cwd)
        try writeGemini(home, id: g2, started: "2026-12-14T22:45:30.000Z", typed: false)
        let argv = "gemini --session-id \(g2)"
        let point = AgentConversation.resumePoint(
            said: g2, named: nil, guessed: nil, last: nil,
            exists: { AgentConversation.Gemini.exists(id: $0, cwd: cwd, home: home) })
        XCTAssertEqual(point, .fresh)
        XCTAssertEqual(AgentResumeStore.resumeInput(for: marker("gemini", argv: argv), at: point), "gemini\n")
    }

    // MARK: - Resume commands

    func testExactResumeCommands() {
        func command(_ agent: String, _ id: String?) -> String? {
            AgentResumeStore.resumeCommand(
                for: AgentMarker(agent: agent, model: nil, cwd: nil, argv: nil, shellPID: nil, startedAt: nil),
                knownConversationID: id)
        }
        XCTAssertEqual(command("pi", a), "pi --session \(a)")
        XCTAssertEqual(command("codex", b), "codex resume \(b)")
        XCTAssertEqual(command("claude", a), "claude --resume \(a)")
        // Without a known conversation: the old "continue the latest".
        XCTAssertEqual(command("pi", nil), "pi -c")
        XCTAssertEqual(command("codex", nil), "codex resume --last")
        XCTAssertEqual(command("opencode", "ses_dc91bcb4effeyduKkGn8US6FFx"),
                       "opencode --session ses_dc91bcb4effeyduKkGn8US6FFx")
        // An id that is not one of its conversations is not used.
        XCTAssertEqual(command("opencode", a), "opencode --continue")
        // An agent without exact resume ignores an id.
        XCTAssertEqual(command("crush", a), "crush -C")
    }

    // MARK: - A lost keeper

    private func marker(_ agent: String, argv: String? = nil) -> AgentMarker {
        AgentMarker(agent: agent, model: nil, cwd: "/p", argv: argv, shellPID: nil, startedAt: nil)
    }

    /// 2026-10-10: started as `claude --resume A`, then `/clear` into B. The
    /// command line still said A, and the keeper's loss resumed A.
    func testWhatTheProcessSaidBeatsTheCommandLine() {
        let point = AgentConversation.resumePoint(
            said: b, named: AgentResumeStore.claudeResumeTarget(argv: "claude --resume \(a)"),
            guessed: a, last: a, exists: { _ in true })
        XCTAssertEqual(point, .conversation(b))
    }

    /// 2026-11-20: four Claudes opened in one folder, one used. The other
    /// three said which conversation they were in, but never wrote it; the
    /// start-time guess then gave all three the used one's, and they resumed
    /// into it. One that never had a conversation starts afresh.
    func testAnAgentThatNeverWroteItsConversationStartsAfresh() {
        let point = AgentConversation.resumePoint(
            said: b, named: nil, guessed: a, last: a, exists: { $0 == a })
        XCTAssertEqual(point, .fresh)
    }

    /// The guess, and then the last one seen, only when the agent said
    /// nothing; and only a conversation that can still be resumed.
    func testWithoutTheAgentsWordTheRestIsTriedInOrder() {
        XCTAssertEqual(AgentConversation.resumePoint(said: nil, named: a, guessed: b, last: b,
                                                     exists: { _ in true }), .conversation(a))
        XCTAssertEqual(AgentConversation.resumePoint(said: nil, named: nil, guessed: b, last: a,
                                                     exists: { _ in true }), .conversation(b))
        XCTAssertEqual(AgentConversation.resumePoint(said: nil, named: a, guessed: nil, last: b,
                                                     exists: { $0 == b }), .conversation(b))
        XCTAssertEqual(AgentConversation.resumePoint(said: nil, named: nil, guessed: nil, last: a,
                                                     exists: { _ in false }), .unknown)
    }

    /// A fresh start runs the command the agent was started with; a command
    /// line that is more than one command is typed and left at the prompt.
    func testAFreshStartRunsWhatStartedIt() {
        XCTAssertEqual(AgentResumeStore.resumeInput(for: marker("claude", argv: "claude --model haiku"), at: .fresh),
                       "claude --model haiku\n")
        XCTAssertEqual(AgentResumeStore.resumeInput(for: marker("claude"), at: .fresh), "claude\n")
        XCTAssertEqual(AgentResumeStore.resumeInput(for: marker("claude", argv: "claude; rm -rf build"), at: .fresh),
                       "claude; rm -rf build")
        // A new conversation: "continue the latest" would be someone else's.
        XCTAssertEqual(AgentResumeStore.resumeInput(for: marker("claude", argv: "claude -c"), at: .fresh), "claude\n")
        XCTAssertEqual(AgentResumeStore.resumeInput(for: marker("claude", argv: "claude --resume"), at: .fresh), "claude\n")
        XCTAssertEqual(AgentResumeStore.resumeInput(
            for: marker("claude", argv: "claude --resume \(a) --model haiku"), at: .fresh), "claude --model haiku\n")
        XCTAssertEqual(AgentResumeStore.resumeInput(for: marker("claude", argv: "claude"), at: .unknown),
                       AgentResumeStore.resumeInput(for: marker("claude", argv: "claude"), knownConversationID: nil))
    }

    /// The conversation saved at quit is this run's only if the marker is of
    /// the same run: a crash can leave a marker for a later one.
    func testASavedConversationCountsOnlyForTheSameRun() {
        let started = Date(timeIntervalSince1970: 1_795_000_000)
        func entry(startedAt: Date?, argv: String = "claude") -> PersistedSession {
            PersistedSession(id: UUID(), name: "s", title: "", cwd: "/p", selected: false, nameSource: "user",
                             gitPanelVisible: nil, runningAgent: "claude", runningArgv: argv,
                             runningConversationID: a, runningStartedAt: startedAt)
        }
        func run(at date: Date?, argv: String = "claude") -> AgentMarker {
            AgentMarker(agent: "claude", model: nil, cwd: "/p", argv: argv, shellPID: 1, startedAt: date)
        }
        XCTAssertEqual(entry(startedAt: started).savedConversation(forRunOf: run(at: started)), a)
        XCTAssertNil(entry(startedAt: started).savedConversation(forRunOf: run(at: started.addingTimeInterval(60))))
        XCTAssertEqual(entry(startedAt: started).savedConversation(forRunOf: nil), a)
        // Saved by a build that kept no start time: by its command line.
        XCTAssertEqual(entry(startedAt: nil).savedConversation(forRunOf: run(at: started)), a)
        XCTAssertNil(entry(startedAt: nil).savedConversation(forRunOf: run(at: started, argv: "claude -c")))
    }

    func testTheRunningAgentIsOwedItsResume() throws {
        let lost = Date()
        let owed = try XCTUnwrap(AgentConversation.lostWithKeeper(
            running: marker("claude"), liveConversationID: b, ended: nil, keeperLostAt: lost))
        XCTAssertEqual(owed.marker.agent, "claude")
        XCTAssertEqual(owed.conversationID, b)
    }

    /// The shell reached its prompt before its own hangup and cleared the
    /// marker, as on 2026-10-10 for three agents of nine.
    func testAnAgentThatEndedAsTheKeeperWentIsStillOwedItsResume() throws {
        let lost = Date()
        for endedAt in [lost.addingTimeInterval(-1), lost.addingTimeInterval(0.3)] {
            let ended = AgentConversation.EndedAgent(marker: marker("claude"), conversationID: b, at: endedAt)
            let owed = try XCTUnwrap(AgentConversation.lostWithKeeper(
                running: nil, liveConversationID: nil, ended: ended, keeperLostAt: lost))
            XCTAssertEqual(owed.conversationID, b)
        }
    }

    /// A resume is owed until the agent shows up running, not merely until it
    /// is typed: a shell that died before running it must not lose it.
    func testATypedResumeIsOwedUntilItsAgentRuns() {
        var owed = OwedResume(agent: marker("claude"), conversationID: b, input: "claude --resume \(b)\n")
        XCTAssertFalse(AgentConversation.confirms(marker("claude"), owed), "not typed yet")
        owed.typedAt = Date()
        XCTAssertFalse(AgentConversation.confirms(marker("pi"), owed))
        XCTAssertTrue(AgentConversation.confirms(marker("claude"), owed))
        XCTAssertTrue(owed.isOwed(at: Date()))
        XCTAssertFalse(owed.isOwed(at: Date().addingTimeInterval(OwedResume.answerWithin + 1)),
                       "a resume that never starts is not retried forever")
    }

    /// A logout ends the keeper's shells, which clear their markers, and then
    /// quits the app: the quit's save must still name the agent.
    func testAnAgentThatEndedWithItsShellIsSavedForResume() {
        let now = Date()
        let shell: pid_t = 4242
        let ended = AgentConversation.EndedAgent(
            marker: AgentMarker(agent: "claude", model: nil, cwd: "/p", argv: nil, shellPID: shell, startedAt: nil),
            conversationID: b, at: now.addingTimeInterval(-2))
        XCTAssertTrue(AgentConversation.endedWithItsShell(ended, now: now, shellIsGone: { _ in true }))
        XCTAssertFalse(AgentConversation.endedWithItsShell(ended, now: now, shellIsGone: { _ in false }),
                       "you quit an agent at its prompt and the shell stays")
        XCTAssertFalse(AgentConversation.endedWithItsShell(
            ended, now: now.addingTimeInterval(60), shellIsGone: { _ in true }))
    }

    /// A shell that outlived a lost keeper (the app holds its own copy of
    /// every pty) ends like any other later on: `exit` closes it, and the
    /// agent you quit first doesn't come back.
    func testAShellThatOutlivedTheKeeperEndsNormallyLater() {
        let lost = Date()
        XCTAssertTrue(AgentConversation.restartsAfterLoss(
            lostAt: lost, endedAt: lost.addingTimeInterval(2), isSessionTerminal: false, agentRunning: false))
        XCTAssertFalse(AgentConversation.restartsAfterLoss(
            lostAt: lost, endedAt: lost.addingTimeInterval(3600), isSessionTerminal: true, agentRunning: false))
        // Its agent never handed it a prompt: still the keeper's doing.
        XCTAssertTrue(AgentConversation.restartsAfterLoss(
            lostAt: lost, endedAt: lost.addingTimeInterval(30), isSessionTerminal: true, agentRunning: true))
        XCTAssertFalse(AgentConversation.restartsAfterLoss(
            lostAt: lost, endedAt: lost.addingTimeInterval(30), isSessionTerminal: false, agentRunning: true))
        let quitLater = AgentConversation.EndedAgent(marker: marker("claude"), conversationID: b,
                                                     at: lost.addingTimeInterval(3600))
        XCTAssertNil(AgentConversation.lostWithKeeper(
            running: nil, liveConversationID: nil, ended: quitLater, keeperLostAt: lost))
    }

    func testAnAgentQuitEarlierIsNotBroughtBack() {
        let lost = Date()
        let ended = AgentConversation.EndedAgent(
            marker: marker("claude"), conversationID: b, at: lost.addingTimeInterval(-60))
        XCTAssertNil(AgentConversation.lostWithKeeper(
            running: nil, liveConversationID: nil, ended: ended, keeperLostAt: lost))
        XCTAssertNil(AgentConversation.lostWithKeeper(
            running: nil, liveConversationID: nil, ended: nil, keeperLostAt: lost))
    }

    // MARK: - Grok

    private let grok1 = "01a2845d-fdb3-7b70-a414-73832b9e72ae"
    private let grok2 = "01a28461-b64d-7271-be06-7c8ca7a88765"

    /// A Grok home with a session as Grok Build 1.0.112 lays one out: the
    /// folder named by the resolved path, percent-encoded, a `summary.json`
    /// and the chat.
    @discardableResult
    private func writeGrok(_ home: URL, id: String, cwd: String, created: String,
                           chat: [String] = []) throws -> URL {
        let encoded = cwd.replacingOccurrences(of: "/", with: "%2F")
        let folder = home.appendingPathComponent("sessions/\(encoded)/\(id)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let summary = #"{"info":{"id":"\#(id)","cwd":"\#(cwd)"},"created_at":"\#(created)","updated_at":"\#(created)"}"#
        try summary.write(to: folder.appendingPathComponent("summary.json"), atomically: true, encoding: .utf8)
        let lines = [#"{"type":"system","content":"You are Grok."}"#] + chat
        try (lines.joined(separator: "\n") + "\n")
            .write(to: folder.appendingPathComponent("chat_history.jsonl"), atomically: true, encoding: .utf8)
        return folder
    }

    func testGrokCommandLineNamesTheSession() {
        typealias G = AgentConversation.Grok
        XCTAssertEqual(G.target(argv: "grok --resume \(grok1)"), grok1)
        XCTAssertEqual(G.target(argv: "grok -r \(grok1.uppercased())"), grok1)
        XCTAssertEqual(G.target(argv: "grok --session-id=\(grok1) fix it"), grok1)
        XCTAssertEqual(G.target(argv: "grok -s \(grok1)"), grok1)
        // A title is a session Wortel can't look up.
        XCTAssertNil(G.target(argv: "grok --resume login-fix"))
        XCTAssertNil(G.target(argv: "grok"))

        XCTAssertTrue(G.resumesLatest(argv: "grok -c"))
        XCTAssertTrue(G.resumesLatest(argv: "grok --continue --always-approve"))
        XCTAssertTrue(G.resumesLatest(argv: "grok --resume"))
        XCTAssertTrue(G.resumesLatest(argv: "grok -r --model grok-4.7"))
        XCTAssertFalse(G.resumesLatest(argv: "grok -r \(grok1)"))
        XCTAssertFalse(G.resumesLatest(argv: "grok fix the build"))
    }

    /// A running Grok holds its session's `events.jsonl` open (lsof on
    /// 1.0.112), which names it whatever started or moved it.
    func testGrokSessionIsTheOneItHoldsOpen() {
        let home = URL(fileURLWithPath: "/Users/someone/.grok")
        let open = [
            "/dev/ttys004",
            "/Users/someone/.grok/logs/grok.log",
            "/Users/someone/.grok/sessions/%2FUsers%2Fsomeone%2Fapp/\(grok1)/events.jsonl",
        ]
        XCTAssertEqual(AgentConversation.Grok.held(inOpenFiles: open, home: home), grok1)
        XCTAssertNil(AgentConversation.Grok.held(inOpenFiles: Array(open.prefix(2)), home: home))
        XCTAssertNil(AgentConversation.Grok.held(
            inOpenFiles: ["/Users/someone/.grok/sessions/%2Fx/not-an-id/events.jsonl"], home: home))
    }

    /// By its start, by the latest, and only in its own folder, `/tmp` as
    /// `/private/tmp` included.
    func testGrokSessionsAreFoundInTheirFolder() throws {
        typealias G = AgentConversation.Grok
        let home = root.appendingPathComponent("grok", isDirectory: true)
        try writeGrok(home, id: grok1, cwd: cwd, created: "2026-12-17T14:18:02.077188Z")
        let later = try writeGrok(home, id: grok2, cwd: cwd, created: "2026-12-17T14:22:05.934498Z")
        // The temporary folder is under `/var`, which is `/private/var`:
        // Grok names the folder by the resolved path, the shell by either.
        let elsewhere = root.appendingPathComponent("elsewhere", isDirectory: true)
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        let physical = AgentResumeStore.physicalPath(elsewhere.path)
        XCTAssertNotEqual(physical, elsewhere.path)
        try writeGrok(home, id: a, cwd: physical, created: "2026-12-17T14:22:05.000Z")

        XCTAssertEqual(G.conversations(cwd: cwd, home: home).count, 2)
        XCTAssertEqual(G.started(near: iso("2026-12-17T14:18:01.000Z"), cwd: cwd, home: home), grok1)
        XCTAssertEqual(G.started(near: iso("2026-12-17T14:22:04.500Z"), cwd: cwd, home: home), grok2)
        XCTAssertNil(G.started(near: iso("2026-12-17T14:20:00.000Z"), cwd: cwd, home: home))
        try FileManager.default.setAttributes([.modificationDate: Date()],
                                              ofItemAtPath: later.appendingPathComponent("chat_history.jsonl").path)
        XCTAssertEqual(G.latest(cwd: cwd, home: home), grok2)
        XCTAssertTrue(G.exists(id: grok1, cwd: cwd, home: home))
        XCTAssertFalse(G.exists(id: grok1, cwd: "/Users/someone/other", home: home))
        XCTAssertEqual(G.conversations(cwd: elsewhere.path, home: home).map(\.id), [a])
        XCTAssertEqual(AgentConversation.resumeWords(agent: "grok", id: grok1), ["--resume", grok1])
        XCTAssertNil(AgentConversation.resumeWords(agent: "grok", id: "login-fix"))
        XCTAssertTrue(AgentConversation.exact.contains("grok"))
    }

    /// The banner's quote: the last answer with words, as a string or as
    /// parts, and none from a session not written since the turn began.
    func testGrokLastAnswer() throws {
        typealias G = AgentConversation.Grok
        let chat = [
            #"{"type":"user","content":[{"type":"text","text":"<user_query>say pong</user_query>"}],"prompt_index":0}"#,
            #"{"type":"assistant","content":"pong","model_id":"grok-4.7"}"#,
            #"{"type":"user","content":[{"type":"text","text":"<user_query>and again</user_query>"}],"prompt_index":1}"#,
            #"{"type":"assistant","content":[{"type":"text","text":"Pong"},{"type":"text","text":"again."}]}"#,
            #"{"type":"assistant","content":[{"type":"tool_use","name":"bash"}]}"#,
        ]
        XCTAssertEqual(G.lastAnswer(inChat: Data(chat.joined(separator: "\n").utf8)), "Pong\n\nagain.")
        XCTAssertEqual(G.lastAnswer(inChat: Data(chat.prefix(2).joined(separator: "\n").utf8)), "pong")
        XCTAssertNil(G.lastAnswer(inChat: Data(chat.prefix(1).joined(separator: "\n").utf8)))

        let home = root.appendingPathComponent("grok-answer", isDirectory: true)
        try writeGrok(home, id: grok1, cwd: cwd, created: "2026-12-17T14:18:02.077188Z", chat: Array(chat.prefix(2)))
        XCTAssertEqual(G.lastAnswer(id: grok1, cwd: cwd, since: Date().addingTimeInterval(-60), home: home), "pong")
        XCTAssertNil(G.lastAnswer(id: grok1, cwd: cwd, since: Date().addingTimeInterval(60), home: home))
    }

    // MARK: - Antigravity CLI

    /// A running `agy` holds its conversation's `brain` folder open from its
    /// first turn (lsof on 1.5.32).
    func testAntigravityConversationIsTheOneItHoldsOpen() {
        typealias A = AgentConversation.Antigravity
        let home = URL(fileURLWithPath: "/Users/someone/.gemini/antigravity-cli")
        let id = "4a3eec9a-e2bf-4f93-bc79-e73d87eab794"
        XCTAssertEqual(A.held(inOpenFiles: [
            "/Users/someone/.gemini/antigravity-cli/log/cli-20261217_091815.log",
            "/Users/someone/.gemini/antigravity-cli/brain/\(id)",
        ], home: home), id)
        XCTAssertEqual(A.held(inOpenFiles: ["/Users/someone/.gemini/antigravity-cli/brain/\(id)/scratch/x"],
                              home: home), id)
        XCTAssertNil(A.held(inOpenFiles: ["/Users/someone/.gemini/antigravity-cli/brain"], home: home))
        XCTAssertNil(A.held(inOpenFiles: ["/Users/someone/.gemini/antigravity-cli/history.jsonl"], home: home))
    }

    /// Two conversations held at once: the one written last is the one it is
    /// in, whatever order the kernel lists them in. And a home reached
    /// through a link (the temporary folder is `/var`, `/private/var` to
    /// the kernel) still matches the physical paths it gives.
    func testTheNewestHeldConversationWinsAndHomeIsResolved() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("agy-held-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let old = "11111111-1111-4111-8111-111111111111", new = "22222222-2222-4222-8222-222222222222"
        for (id, age) in [(old, -600.0), (new, -5.0)] {
            let folder = home.appendingPathComponent("brain/\(id)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: age)],
                                                  ofItemAtPath: folder.path)
        }
        let physical = AgentConversation.resolved(home.path)
        XCTAssertNotEqual(physical, home.path, "the test needs a home behind a link")
        for order in [[old, new], [new, old]] {
            XCTAssertEqual(AgentConversation.Antigravity.held(
                inOpenFiles: order.map { "\(physical)/brain/\($0)" }, home: home), new)
        }
    }

    func testAntigravityCommandLineNamesTheConversation() throws {
        typealias A = AgentConversation.Antigravity
        let id = "7031b967-0f87-4a40-b466-f87e35d8cc5d"
        XCTAssertEqual(A.target(argv: "agy --conversation \(id)"), id)
        XCTAssertEqual(A.target(argv: "agy -r \(id) --model x"), id)
        XCTAssertEqual(A.target(argv: "agy --resume=\(id)"), id)
        XCTAssertEqual(A.target(argv: "agy -conversation \(id)"), id)
        XCTAssertNil(A.target(argv: "agy -c"))
        XCTAssertEqual(AgentConversation.resumeWords(agent: "agy", id: id), ["--conversation", id])

        let home = root.appendingPathComponent("agy", isDirectory: true)
        try FileManager.default.createDirectory(at: home.appendingPathComponent("conversations"),
                                                withIntermediateDirectories: true)
        try Data().write(to: home.appendingPathComponent("conversations/\(id).db"))
        XCTAssertTrue(A.exists(id: id, home: home))
        XCTAssertFalse(A.exists(id: "4a3eec9a-e2bf-4f93-bc79-e73d87eab794", home: home))
        XCTAssertTrue(AgentConversation.exact.contains("agy"))
    }
}
