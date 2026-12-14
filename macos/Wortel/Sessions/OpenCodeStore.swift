import Foundation
import SQLite3

/// What OpenCode keeps of its conversations, read from its own database,
/// never written: which folder a conversation belongs to (for resume), the
/// start of its last answer (for the finished-turn banner), the prompts
/// typed to it (for ⌘Y) and a conversation's latest messages (for a voice
/// call, `conversation`).
///
/// OpenCode V2 keeps everything in one SQLite file,
/// `$XDG_DATA_HOME/opencode/opencode.db` (`~/.local/share/opencode`), served
/// by its background process and opened here read-only. The tables, read
/// from OpenCode 2.4.3 on 2026-12-02:
///
/// - `session_v2`: one row per conversation, `id` (`ses_…`) and `directory`.
/// - `session_message`: `session_id`, `type` (`user`, `assistant`, `idle`),
///   `seq`, `time_created` (milliseconds) and `data`, JSON. A user message's
///   `data.text` is what was typed.
/// - `session_part`: an assistant message's pieces by `message_id`, in
///   `ordinal` order; a `type` of `text` is prose, `data.text` its words
///   (the others are `reasoning` and `tool`).
///
/// A schema nobody documents, so every read is allowed to find nothing: a
/// table renamed costs the quote, the history or the folder check, and never
/// more. The 1.x line (`opencode-ai`) kept another layout and reports no
/// status, so Wortel has nothing of its to read.
enum OpenCodeStore {
    /// The database, as OpenCode resolves it: `OPENCODE_DB` when it is a
    /// path, else under `XDG_DATA_HOME` if Wortel was started with one, else
    /// under home. (Wortel is started by launchd and sees no shell's
    /// exports, so in practice the default.)
    static func database(environment: [String: String] = ProcessInfo.processInfo.environment,
                         home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        if let value = environment["OPENCODE_DB"], value.hasPrefix("/") { return URL(fileURLWithPath: value) }
        let data: URL
        if let value = environment["XDG_DATA_HOME"], value.hasPrefix("/") {
            data = URL(fileURLWithPath: value, isDirectory: true)
        } else {
            data = home.appendingPathComponent(".local/share", isDirectory: true)
        }
        return data.appendingPathComponent("opencode/opencode.db")
    }

    // MARK: - Conversations

    /// Whether `id` is one of OpenCode's conversations as its status reports
    /// name them: `ses_` and the rest of its id. A report's id is the
    /// conversation's own when it fits the protocol's 32 characters, which
    /// OpenCode's always have (30); one that did not is sent as `ses_` and 16
    /// hex digits of a hash, which no conversation is called, and is left.
    static func isConversation(_ id: String) -> Bool {
        id.hasPrefix("ses_") && id.count >= 24 && id.count <= 32
            && id.dropFirst(4).allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    /// The conversation a command line asks for: `--session <id>` or `-s <id>`.
    static func target(argv: String?) -> String? {
        let words = AgentCommandLine.words(argv)
        for (index, word) in words.enumerated() {
            if word.hasPrefix("--session=") {
                let id = String(word.dropFirst("--session=".count))
                return isConversation(id) ? id : nil
            }
            guard word == "--session" || word == "-s", index + 1 < words.count else { continue }
            return isConversation(words[index + 1]) ? words[index + 1] : nil
        }
        return nil
    }

    /// Where a conversation was held, if the database answers.
    enum Directory: Equatable {
        case found(String)
        /// The database answered and has no such conversation.
        case missing
        /// No database, or not one this can read.
        case unknown
    }

    static func directory(of id: String, database: URL = database()) -> Directory {
        // Asked on the main thread (a restore, a resume), so it barely waits:
        // `.unknown` takes the id OpenCode itself reported.
        guard let db = Database(database, wait: 50) else { return .unknown }
        guard let rows = db.rows("SELECT directory FROM session_v2 WHERE id = ?1", [id]) else { return .unknown }
        guard let directory = rows.first?.first.flatMap({ $0 }) else { return .missing }
        return .found(directory)
    }

    /// The words of the last answer in conversation `id`, if it was given
    /// since `since`: the prose of the newest assistant message, joined, for
    /// `AgentAnswer.summary` to shape. A message that only called a tool has
    /// none, and is no answer.
    static func lastAnswer(conversation id: String, since: Date, database: URL = database()) -> String? {
        guard let db = Database(database) else { return nil }
        let sql = """
            SELECT p.data FROM session_part p
            WHERE p.type = 'text' AND p.message_id = (
                SELECT m.id FROM session_message m
                WHERE m.session_id = ?1 AND m.type = 'assistant' AND m.time_created >= ?2
                ORDER BY m.seq DESC LIMIT 1)
            ORDER BY p.ordinal
            """
        guard let rows = db.rows(sql, [id, Int64(since.timeIntervalSince1970 * 1000)]) else { return nil }
        let text = rows.compactMap { $0.first.flatMap { $0 } }
            .compactMap { Self.text(ofJSON: $0) }
            .joined(separator: "\n\n")
        return text.isEmpty ? nil : text
    }

    /// One prompt as OpenCode keeps it.
    struct Prompt: Equatable {
        let text: String
        let date: Date
        let directory: String
    }

    /// The newest `limit` prompts typed to OpenCode, in every folder, newest
    /// first. Not a subagent's conversation (`parent_id`): those prompts are
    /// OpenCode's own words. Nor a voice call's (`voiceFolderPrefix`): those
    /// are the call's notes to its mind, and deleted when it ends. Bounded by
    /// the query, so a year of use costs the same.
    static func prompts(limit: Int, database: URL = database()) -> [Prompt] {
        guard let db = Database(database) else { return [] }
        let sql = """
            SELECT m.data, m.time_created, s.directory FROM session_message m
            JOIN session_v2 s ON s.id = m.session_id
            WHERE m.type = 'user' AND s.parent_id IS NULL AND s.directory NOT LIKE ?2
            ORDER BY m.time_created DESC LIMIT ?1
            """
        let voice = "%/" + voiceFolderPrefix + "%"
        return (db.rows(sql, [Int64(limit), voice]) ?? []).compactMap { row in
            guard row.count == 3, let data = row[0], let text = text(ofJSON: data),
                  let millis = row[1].flatMap(Double.init), let directory = row[2] else { return nil }
            return Prompt(text: text, date: Date(timeIntervalSince1970: millis / 1000), directory: directory)
        }
    }

    /// The start of the folder a voice call's OpenCode is held in
    /// (`OpenCodeMind.workFolder`).
    static let voiceFolderPrefix = "wortel-voice-opencode-"

    /// The newest `limit` messages of conversation `id`, oldest first, as
    /// lines of JSON as Claude Code's, Codex's and Pi's files are, for a
    /// voice call to read the same way (`VoiceText.openCodeActivity` and
    /// the rest): a message each, `timestamp` (when it began, ISO 8601),
    /// `type` (`user`, `assistant`, `idle`, `synthetic`), `message` (its
    /// `data`) and `parts` (an assistant message's, in order, each its
    /// `data`). Nil when the database can't be read.
    static func conversation(_ id: String, limit: Int, database: URL = database()) -> Data? {
        guard let db = Database(database) else { return nil }
        let messagesSQL = """
            SELECT id, type, time_created, data FROM (
                SELECT id, type, time_created, data, seq FROM session_message
                WHERE session_id = ?1 ORDER BY seq DESC LIMIT ?2)
            ORDER BY seq
            """
        guard let messages = db.rows(messagesSQL, [id, Int64(limit)]) else { return nil }
        let oldest = messages.first?[2].flatMap { Int64($0) } ?? 0
        let partsSQL = """
            SELECT message_id, data FROM session_part
            WHERE session_id = ?1 AND time_created >= ?2 ORDER BY message_id, ordinal
            """
        var parts: [String: [Any]] = [:]
        for row in db.rows(partsSQL, [id, oldest]) ?? [] {
            guard row.count == 2, let message = row[0], let json = row[1],
                  let part = try? JSONSerialization.jsonObject(with: Data(json.utf8)) else { continue }
            parts[message, default: []].append(part)
        }
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var lines: [Data] = []
        for row in messages {
            guard row.count == 4, let messageID = row[0], let type = row[1],
                  let millis = row[2].flatMap(Double.init), let json = row[3] else { continue }
            var line: [String: Any] = [
                "timestamp": format.string(from: Date(timeIntervalSince1970: millis / 1000)),
                "type": type,
                "message": (try? JSONSerialization.jsonObject(with: Data(json.utf8))) ?? [:],
            ]
            if let found = parts[messageID] { line["parts"] = found }
            if let data = try? JSONSerialization.data(withJSONObject: line) { lines.append(data) }
        }
        return Data(lines.joined(separator: [UInt8(ascii: "\n")]))
    }

    /// The `text` of a JSON object, if it has any.
    static func text(ofJSON json: String) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let text = object["text"] as? String,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }

    // MARK: - SQLite

    /// One read-only connection, closed when it goes. Opened per read: reads
    /// are rare (a resume, a turn's end, ⌘Y) and holding the file open would
    /// hold OpenCode's write-ahead log back.
    private final class Database {
        private var handle: OpaquePointer?

        init?(_ url: URL, wait: Int32 = 250) {
            // The path can come from a session's environment (`OPENCODE_DB`),
            // so the file is read as untrusted: only a regular file of this
            // user's, and with SQLite's trusted schema off, so a view or a
            // trigger in it can't call a function on Wortel's side
            // (security review, 2026-12-14).
            guard Self.isOwnRegularFile(url.path),
                  sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK,
                  sqlite3_exec(handle, "PRAGMA trusted_schema = OFF", nil, nil, nil) == SQLITE_OK
            else {
                sqlite3_close(handle)
                return nil
            }
            // OpenCode may be writing; a moment's wait, never a hang.
            sqlite3_busy_timeout(handle, wait)
        }

        /// Whether `path` is a regular file (after links) owned by the user
        /// Wortel runs as.
        static func isOwnRegularFile(_ path: String) -> Bool {
            var info = stat()
            return stat(path, &info) == 0 && (info.st_mode & S_IFMT) == S_IFREG && info.st_uid == getuid()
        }

        deinit { sqlite3_close(handle) }

        /// Every row's columns as text, or nil when the query can't run (a
        /// table or column that isn't there).
        func rows(_ sql: String, _ arguments: [Any]) -> [[String?]]? {
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
            defer { sqlite3_finalize(statement) }
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            for (index, argument) in arguments.enumerated() {
                let position = Int32(index + 1)
                switch argument {
                case let text as String: sqlite3_bind_text(statement, position, text, -1, transient)
                case let number as Int64: sqlite3_bind_int64(statement, position, number)
                default: return nil
                }
            }
            var rows: [[String?]] = []
            while true {
                let step = sqlite3_step(statement)
                if step == SQLITE_DONE { return rows }
                guard step == SQLITE_ROW else { return nil }
                let count = sqlite3_column_count(statement)
                rows.append((0..<count).map { column in
                    sqlite3_column_text(statement, column).map { String(cString: $0) }
                })
            }
        }
    }
}
