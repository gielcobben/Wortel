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

    func testTheDatabaseFollowsXDG() {
        let home = URL(fileURLWithPath: "/Users/x")
        XCTAssertEqual(OpenCodeStore.database(environment: [:], home: home).path,
                       "/Users/x/.local/share/opencode/opencode.db")
        XCTAssertEqual(OpenCodeStore.database(environment: ["XDG_DATA_HOME": "/data"], home: home).path,
                       "/data/opencode/opencode.db")
    }
}
