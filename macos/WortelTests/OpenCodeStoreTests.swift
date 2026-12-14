import SQLite3
import XCTest

/// OpenCode's database as `OpenCodeStore` reads it: a copy of the three
/// tables it uses, in the shape OpenCode 2.4.3 wrote them on 2026-12-02,
/// with only the columns read. A drift there shows nothing rather than
/// failing, so what is pinned here is that each read finds what it should,
/// and that a database it can't read answers "unknown", never "missing".
final class OpenCodeStoreTests: XCTestCase {
    private var root: URL!
    private var database: URL { root.appendingPathComponent("opencode.db") }

    private let conversation = "ses_dc91bcb4effeyduKkGn8US6FFx"

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenCodeStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try execute("""
            CREATE TABLE session_v2 (id TEXT PRIMARY KEY, directory TEXT NOT NULL, title TEXT NOT NULL, parent_id TEXT);
            CREATE TABLE session_message (id TEXT PRIMARY KEY, session_id TEXT NOT NULL, type TEXT NOT NULL,
                seq INTEGER NOT NULL, time_created INTEGER NOT NULL, time_updated INTEGER NOT NULL, data TEXT NOT NULL);
            CREATE TABLE session_part (message_id TEXT NOT NULL, session_id TEXT NOT NULL, ordinal INTEGER NOT NULL,
                type TEXT NOT NULL, call_id TEXT, time_created INTEGER NOT NULL, time_updated INTEGER NOT NULL,
                data TEXT NOT NULL);
            INSERT INTO session_v2 VALUES ('\(conversation)', '/Users/me/project', 'Purpose of calc.py', NULL);
            INSERT INTO session_v2 VALUES ('ses_other0000000000000000000', '/Users/me/other', 'Other', NULL);
            INSERT INTO session_v2 VALUES ('ses_child0000000000000000000', '/Users/me/project', 'Subagent', '\(conversation)');
            INSERT INTO session_message VALUES ('m6', 'ses_child0000000000000000000', 'user', 1, 3000000, 3000000,
                '{"text":"You are a subagent. Read calc.py."}');
            INSERT INTO session_message VALUES ('m1', '\(conversation)', 'user', 1, 1000000, 1000000,
                '{"time":{"created":1000000},"text":"What does calc.py do?","files":[]}');
            INSERT INTO session_message VALUES ('m2', '\(conversation)', 'assistant', 2, 1001000, 1001000,
                '{"content":[],"finish":"tool-calls"}');
            INSERT INTO session_part VALUES ('m2', '\(conversation)', 0, 'reasoning', NULL, 1001000, 1001000,
                '{"type":"reasoning","text":"Let me read it."}');
            INSERT INTO session_part VALUES ('m2', '\(conversation)', 1, 'tool', 'c1', 1001000, 1001000,
                '{"type":"tool","name":"read"}');
            INSERT INTO session_message VALUES ('m3', '\(conversation)', 'assistant', 3, 1002000, 1002000,
                '{"content":[],"finish":"stop"}');
            INSERT INTO session_part VALUES ('m3', '\(conversation)', 0, 'text', NULL, 1002000, 1002000,
                '{"type":"text","text":"`calc.py` defines **add**."}');
            INSERT INTO session_part VALUES ('m3', '\(conversation)', 1, 'text', NULL, 1002000, 1002000,
                '{"type":"text","text":"Nothing else."}');
            INSERT INTO session_message VALUES ('m4', 'ses_other0000000000000000000', 'user', 1, 2000000, 2000000,
                '{"text":"Run the tests"}');
            INSERT INTO session_message VALUES ('m5', '\(conversation)', 'idle', 4, 1003000, 1003000,
                '{"outcome":"succeeded"}');
            """)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func execute(_ sql: String) throws {
        var handle: OpaquePointer?
        guard sqlite3_open(database.path, &handle) == SQLITE_OK else { throw CocoaError(.fileWriteUnknown) }
        defer { sqlite3_close(handle) }
        var error: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(handle, sql, nil, nil, &error) == SQLITE_OK else {
            let message = error.map { String(cString: $0) } ?? "?"
            sqlite3_free(error)
            XCTFail(message)
            throw CocoaError(.fileWriteUnknown)
        }
    }

    func testAConversationsFolder() {
        XCTAssertEqual(OpenCodeStore.directory(of: conversation, database: database), .found("/Users/me/project"))
        XCTAssertEqual(OpenCodeStore.directory(of: "ses_nothere00000000000000000", database: database), .missing)
        // No database, or one without the table: nothing is said against the id.
        XCTAssertEqual(OpenCodeStore.directory(of: conversation, database: root.appendingPathComponent("none.db")),
                       .unknown)
        try? execute("DROP TABLE session_v2")
        XCTAssertEqual(OpenCodeStore.directory(of: conversation, database: database), .unknown)
    }

    /// The prose of the newest answer, every text part of it in order; a
    /// message that only thought and called a tool is not the answer.
    func testTheLastAnswer() {
        XCTAssertEqual(OpenCodeStore.lastAnswer(conversation: conversation, since: Date(timeIntervalSince1970: 999),
                                                database: database),
                       "`calc.py` defines **add**.\n\nNothing else.")
        XCTAssertEqual(AgentAnswer.summary(ofMarkdown: "`calc.py` defines **add**.\n\nNothing else."),
                       "calc.py defines add.")
        // Given before the turn began: not this turn's answer.
        XCTAssertNil(OpenCodeStore.lastAnswer(conversation: conversation, since: Date(timeIntervalSince1970: 1003),
                                              database: database))
        XCTAssertNil(OpenCodeStore.lastAnswer(conversation: "ses_nothere00000000000000000",
                                              since: .distantPast, database: database))
    }

    /// Newest first, and never what OpenCode wrote to a subagent (the newest
    /// row here).
    func testThePromptsNewestFirst() {
        let prompts = OpenCodeStore.prompts(limit: 10, database: database)
        XCTAssertEqual(prompts.map(\.text), ["Run the tests", "What does calc.py do?"])
        XCTAssertEqual(prompts.map(\.directory), ["/Users/me/other", "/Users/me/project"])
        XCTAssertEqual(prompts.last?.date, Date(timeIntervalSince1970: 1000))
        XCTAssertEqual(OpenCodeStore.prompts(limit: 1, database: database).count, 1)
    }

    /// What OpenCode's status records call a conversation, and what a
    /// command line asks for.
    func testConversationIDs() {
        XCTAssertTrue(OpenCodeStore.isConversation(conversation))
        // A record id OpenCode had to hash: no conversation is called that.
        XCTAssertFalse(OpenCodeStore.isConversation("ses_4b2d2ff66c98b2a1"))
        XCTAssertFalse(OpenCodeStore.isConversation("ses_dc91bcb4effe;rm -rf ~"))
        XCTAssertFalse(OpenCodeStore.isConversation("build/test"))
        XCTAssertEqual(OpenCodeStore.target(argv: "opencode --session \(conversation)"), conversation)
        XCTAssertEqual(OpenCodeStore.target(argv: "opencode -s \(conversation) --auto"), conversation)
        XCTAssertEqual(OpenCodeStore.target(argv: "opencode --session=\(conversation)"), conversation)
        XCTAssertNil(OpenCodeStore.target(argv: "opencode --continue"))
        XCTAssertEqual(AgentConversation.resumeWords(agent: "opencode", id: conversation), ["--session", conversation])
        XCTAssertEqual(AgentConversation.observe(agent: "opencode", livePID: nil, cwd: "/x",
                                                 argv: "opencode -s \(conversation)", startedAt: nil),
                       conversation)
    }

    // MARK: A voice call's reading (2026-12-14)

    /// A second conversation, in the shapes OpenCode 2.4.3 wrote on
    /// 2026-12-14 (read from its database, words and paths made up): a turn
    /// that read and wrote a file and answered, a note of OpenCode's own,
    /// and a turn that failed before a word.
    private let voiceRead = "ses_d89ec025cffel90ypQXSNJlP4M"

    private func addVoiceRead() throws {
        let c = voiceRead
        try execute("""
            INSERT INTO session_v2 VALUES ('\(c)', '/Users/me/shop', 'Shop page', NULL);
            INSERT INTO session_message VALUES ('v1', '\(c)', 'user', 1, 5000000, 5000000,
                '{"time":{"created":5000000},"text":"Add a README","files":[],"agents":[]}');
            INSERT INTO session_message VALUES ('v2', '\(c)', 'assistant', 2, 5001000, 5002000,
                '{"time":{"created":5001000,"completed":5002000},"agent":"build","model":{"id":"big-pickle","providerID":"opencode"},"content":[],"finish":"tool-calls"}');
            INSERT INTO session_part VALUES ('v2', '\(c)', 0, 'reasoning', NULL, 5001000, 5001000,
                '{"type":"reasoning","text":"Look first."}');
            INSERT INTO session_part VALUES ('v2', '\(c)', 1, 'text', NULL, 5001000, 5001000,
                '{"type":"text","text":"Let me look at the page first."}');
            INSERT INTO session_part VALUES ('v2', '\(c)', 2, 'tool', 'call_1', 5001000, 5001000,
                '{"type":"tool","id":"call_1","name":"read","executed":false,"state":{"status":"completed","input":{"path":"/Users/me/shop/index.html"}}}');
            INSERT INTO session_part VALUES ('v2', '\(c)', 3, 'tool', 'call_2', 5001500, 5001500,
                '{"type":"tool","id":"call_2","name":"write","executed":false,"state":{"status":"running","input":{"path":"/Users/me/shop/README.md","content":"# Shop"}}}');
            INSERT INTO session_message VALUES ('v3', '\(c)', 'synthetic', 3, 5002500, 5002500,
                '{"metadata":{"notice":"x"},"time":{"created":5002500},"text":"A note of its own.","description":"note"}');
            INSERT INTO session_message VALUES ('v4', '\(c)', 'assistant', 4, 5003000, 5004000,
                '{"time":{"created":5003000},"agent":"build","content":[],"finish":"stop"}');
            INSERT INTO session_part VALUES ('v4', '\(c)', 0, 'text', NULL, 5003000, 5003000,
                '{"type":"text","text":"I added a README with how to run it."}');
            INSERT INTO session_message VALUES ('v5', '\(c)', 'idle', 5, 5004000, 5004000,
                '{"time":{"created":5004000},"outcome":"succeeded"}');
            INSERT INTO session_message VALUES ('v6', '\(c)', 'user', 6, 6000000, 6000000,
                '{"time":{"created":6000000},"text":"Now deploy it","files":[],"agents":[]}');
            INSERT INTO session_message VALUES ('v7', '\(c)', 'assistant', 7, 6001000, 6001000,
                '{"time":{"created":6001000,"completed":6001100},"agent":"build","content":[],"finish":"error","error":{"type":"provider.free-limit","message":"Free usage limit reached.","status":429}}');
            INSERT INTO session_message VALUES ('v8', '\(c)', 'idle', 8, 6001100, 6001100,
                '{"time":{"created":6001100},"outcome":"failed","error":{"type":"provider.free-limit","message":"Free usage limit reached.","status":429}}');
            """)
    }

    /// The conversation as lines a call reads, oldest first, each stamped,
    /// with its parts; the latest `limit` only.
    func testAConversationAsLines() throws {
        try addVoiceRead()
        let data = try XCTUnwrap(OpenCodeStore.conversation(voiceRead, limit: 100, database: database))
        let lines = data.split(separator: UInt8(ascii: "\n")).compactMap {
            try? JSONSerialization.jsonObject(with: Data($0)) as? [String: Any]
        }
        XCTAssertEqual(lines.compactMap { $0["type"] as? String },
                       ["user", "assistant", "synthetic", "assistant", "idle", "user", "assistant", "idle"])
        XCTAssertEqual(lines.first?["timestamp"] as? String, "1970-01-01T01:23:20.000Z")
        XCTAssertEqual((lines[1]["parts"] as? [[String: Any]])?.count, 4)
        let tail = try XCTUnwrap(OpenCodeStore.conversation(voiceRead, limit: 3, database: database))
        XCTAssertEqual(tail.split(separator: UInt8(ascii: "\n")).count, 3)
        XCTAssertNil(OpenCodeStore.conversation(voiceRead, limit: 3, database: root.appendingPathComponent("none.db")))
    }

    /// What a call says of it: the turn's answer, the failure of a turn
    /// with none (never the turn before's answer), its step while it
    /// works, and the conversation without tools, thinking or notes.
    func testACallReadsOpenCode() throws {
        try addVoiceRead()
        let data = try XCTUnwrap(OpenCodeStore.conversation(voiceRead, limit: 100, database: database))
        XCTAssertEqual(VoiceText.lastOpenCodeMessage(data), "OpenCode stopped with an error: Free usage limit reached.")
        // The turn before, read from its start.
        let first = VoiceText.tail(data, since: Date(timeIntervalSince1970: 5000))
        let answered = Data(first.split(separator: UInt8(ascii: "\n")).prefix(5).joined(separator: [UInt8(ascii: "\n")]))
        XCTAssertEqual(VoiceText.lastOpenCodeMessage(answered), "I added a README with how to run it.")
        // A turn begun after the last line has no answer yet.
        XCTAssertNil(VoiceText.lastOpenCodeMessage(VoiceText.tail(data, since: Date(timeIntervalSince1970: 7000))))
        // Mid-turn: the step it is on and what it has said.
        let working = Data(first.split(separator: UInt8(ascii: "\n")).prefix(2).joined(separator: [UInt8(ascii: "\n")]))
        let activity = VoiceText.openCodeActivity(working)
        XCTAssertEqual(activity.lastStep, "editing README.md")
        XCTAssertEqual(activity.messageThisTurn, "Let me look at the page first.")
        XCTAssertEqual(activity.lastEntryAt, Date(timeIntervalSince1970: 5001))
        let messages = VoiceText.openCodeMessages(data)
        XCTAssertEqual(messages.map(\.fromUser), [true, false, true])
        XCTAssertEqual(messages.map(\.text), [
            "Add a README", "Let me look at the page first.\n\nI added a README with how to run it.", "Now deploy it",
        ])
    }

    /// ⌘Y never offers what a voice call wrote to its OpenCode.
    func testAVoiceCallsPromptsAreNotHistory() throws {
        try execute("""
            INSERT INTO session_v2 VALUES ('ses_voice000000000000000000000', '/private/var/folders/x/T/wortel-voice-opencode-sh.wortel', 'Wortel voice call', NULL);
            INSERT INTO session_message VALUES ('w1', 'ses_voice000000000000000000000', 'user', 1, 9000000, 9000000,
                '{"text":"<session_state>idle</session_state>"}');
            """)
        XCTAssertEqual(OpenCodeStore.prompts(limit: 10, database: database).map(\.text), ["Run the tests", "What does calc.py do?"])
    }

    func testTheDatabaseFollowsXDG() {
        let home = URL(fileURLWithPath: "/Users/x")
        XCTAssertEqual(OpenCodeStore.database(environment: ["OPENCODE_DB": "/db/oc.db", "XDG_DATA_HOME": "/data"], home: home).path,
                       "/db/oc.db")
        XCTAssertEqual(OpenCodeStore.database(environment: [:], home: home).path,
                       "/Users/x/.local/share/opencode/opencode.db")
        XCTAssertEqual(OpenCodeStore.database(environment: ["XDG_DATA_HOME": "/data"], home: home).path,
                       "/data/opencode/opencode.db")
    }

    /// The path can come from a session's environment, so only a regular
    /// file is opened (security review, 2026-12-14): a folder or a pipe
    /// in its place reads as nothing, and a link to the real file still
    /// reads.
    func testOnlyARegularFileIsRead() throws {
        try addVoiceRead()
        let folder = root.appendingPathComponent("folder.db", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        XCTAssertNil(OpenCodeStore.conversation(voiceRead, limit: 3, database: folder))
        let pipe = root.appendingPathComponent("pipe.db")
        XCTAssertEqual(mkfifo(pipe.path, 0o600), 0)
        XCTAssertNil(OpenCodeStore.conversation(voiceRead, limit: 3, database: pipe))
        let link = root.appendingPathComponent("link.db")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: database)
        XCTAssertNotNil(OpenCodeStore.conversation(voiceRead, limit: 3, database: link))
    }
}
