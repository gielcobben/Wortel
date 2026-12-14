import Foundation

/// What a voice call reads of Codex's and Pi's own files and OpenCode's
/// database, as it reads
/// Claude Code's transcript (`lastClaudeMessage`, `claudeActivity`,
/// `sessionMessages`): the whole last answer, what the agent is doing in
/// its turn, and the conversation. Pure, over a file's tail (newest last,
/// the first line perhaps cut); the call finds the file the way a turn's
/// answer is found (`AgentConversation.Codex.file`, `AgentConversation.Pi.current`)
/// and reads it off main.
///
/// The layouts were read on 2026-12-12 from Codex 0.174.0 (`codex-tui`
/// rollouts, and 0.167 to 0.173 for what changed) and Pi 0.82.1 (its own
/// `docs/session-format.md`, session version 3), as `AgentAnswer` reads them.
/// Only kinds and keys were read from the files on this Mac: the fixtures in
/// the tests are written by hand.
extension VoiceText {

    // MARK: - Codex

    /// Codex's last answer in a rollout tail, whole (cut to `updateLimit`):
    /// the turn's `task_complete` with its `last_agent_message`, else the
    /// newest assistant message. Its commentary while it works is a message
    /// too (`phase` `commentary`), so mid-turn this is what it said last.
    static func lastCodexMessage(_ data: Data) -> String? {
        for entry in AgentAnswer.entries(data) {
            guard let payload = entry["payload"] as? [String: Any] else { continue }
            let kind = payload["type"] as? String
            if entry["type"] as? String == "event_msg", kind == "task_complete",
               let text = (payload["last_agent_message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !text.isEmpty {
                return cut(text)
            }
            guard entry["type"] as? String == "response_item", kind == "message",
                  payload["role"] as? String == "assistant" else { continue }
            let text = codexText(payload)
            if !text.isEmpty { return cut(text) }
        }
        return nil
    }

    /// What Codex is doing in its current turn, from a rollout tail: its
    /// latest step, when the rollout last moved, and what it has said since
    /// the turn began (`task_started`, or the user's prompt). Codex writes
    /// each step as it happens: a command is a `custom_tool_call` (`exec`,
    /// 0.167 on) or a `function_call` (`exec_command`, before), and when it
    /// ends an `item_completed` whose `CommandExecution` says what kind it
    /// was (`parsed_cmd`: read, search, list_files) and whose `FileChange`
    /// names the files.
    static func codexActivity(_ data: Data) -> ClaudeActivity {
        var activity = ClaudeActivity()
        for entry in AgentAnswer.entries(data) {
            guard let payload = entry["payload"] as? [String: Any] else { continue }
            let type = entry["type"] as? String
            let kind = payload["type"] as? String
            if activity.lastEntryAt == nil, type == "response_item" || type == "event_msg",
               let at = AgentFiles.date(entry["timestamp"]) {
                activity.lastEntryAt = at
            }
            if type == "event_msg", kind == "task_started" { break }
            switch (type, kind) {
            case ("response_item", "message"):
                let role = payload["role"] as? String
                if role == "user", !codexPrompt(payload).isEmpty { return activity }
                guard role == "assistant", activity.messageThisTurn == nil else { continue }
                let text = codexText(payload)
                if !text.isEmpty { activity.messageThisTurn = cut(text) }
            case ("response_item", "custom_tool_call"), ("response_item", "function_call"):
                if activity.lastStep == nil { activity.lastStep = codexCallStep(payload["name"] as? String) }
            case ("response_item", "web_search_call"):
                if activity.lastStep == nil { activity.lastStep = "searching the web" }
            case ("event_msg", "item_completed"):
                if activity.lastStep == nil, let item = payload["item"] as? [String: Any] {
                    activity.lastStep = codexItemStep(item)
                }
            default:
                continue
            }
        }
        return activity
    }

    /// The conversation in a Codex rollout, oldest first: the user's prompts
    /// and Codex's messages (its commentary and final answers of a turn
    /// joined), without its commands, its reasoning or the notes Codex adds
    /// as user messages (the folder's context, AGENTS.md, an interruption).
    static func codexMessages(_ data: Data) -> [SessionMessage] {
        var messages: [SessionMessage] = []
        for entry in Array(AgentAnswer.entries(data)).reversed() {
            guard entry["type"] as? String == "response_item",
                  let payload = entry["payload"] as? [String: Any],
                  payload["type"] as? String == "message" else { continue }
            let at = AgentFiles.date(entry["timestamp"])
            switch payload["role"] as? String {
            case "user":
                let text = codexPrompt(payload)
                if !text.isEmpty { messages.append(SessionMessage(at: at, fromUser: true, text: text)) }
            case "assistant":
                let text = codexText(payload)
                if !text.isEmpty { appendReply(text, at: at, to: &messages) }
            default:
                continue
            }
        }
        return messages
    }

    /// An assistant message's words: its `output_text` blocks.
    private static func codexText(_ payload: [String: Any]) -> String {
        (payload["content"] as? [[String: Any]] ?? [])
            .filter { $0["type"] as? String == "output_text" }
            .compactMap { $0["text"] as? String }
            .joined(separator: "\n\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A user message's words, without what Codex adds as user messages
    /// itself: notes in a tag of its own (`<environment_context>`,
    /// `<turn_aborted>`, `<user_instructions>`, an image's), and the
    /// project's AGENTS.md. Empty when it is only that.
    private static func codexPrompt(_ payload: [String: Any]) -> String {
        (payload["content"] as? [[String: Any]] ?? [])
            .filter { $0["type"] as? String == "input_text" }
            .compactMap { $0["text"] as? String }
            .filter { !isCodexNote($0) }
            .joined(separator: "\n\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether a user text block is Codex's own note rather than the user's.
    static func isCodexNote(_ text: String) -> Bool {
        let start = text.drop { $0.isWhitespace }
        if start.hasPrefix("# AGENTS.md instructions") || start.hasPrefix("<image") || start.hasPrefix("</image") {
            return true
        }
        return start.range(of: #"^<[a-z]+(_[a-z]+)+>"#, options: .regularExpression) != nil
    }

    /// A call that is running: what it is, said the way a person would.
    private static func codexCallStep(_ name: String?) -> String {
        switch name {
        case "exec", "exec_command", "shell", "local_shell", "write_stdin": "running a command"
        case "apply_patch": "editing files"
        case "view_image": "looking at an image"
        case let name?: "using " + name
        case nil: "using a tool"
        }
    }

    /// A step that has finished: its kind, from what Codex itself read of it.
    private static func codexItemStep(_ item: [String: Any]) -> String? {
        switch item["type"] as? String {
        case "CommandExecution":
            let parsed = (item["parsed_cmd"] as? [[String: Any]])?.last
            switch parsed?["type"] as? String {
            case "read":
                let name = (parsed?["name"] as? String) ?? (parsed?["path"] as? String).map { ($0 as NSString).lastPathComponent }
                return "reading " + (name ?? "a file")
            case "search": return "searching the files"
            case "list_files": return "listing files"
            default: return "running a command"
            }
        case "FileChange":
            let files = (item["changes"] as? [String: Any])?.keys.map { ($0 as NSString).lastPathComponent }.sorted() ?? []
            return files.count == 1 ? "editing " + files[0] : files.isEmpty ? "editing files" : "editing \(files.count) files"
        default:
            return nil
        }
    }

    // MARK: - Pi

    /// Pi's last answer in a session file's tail, whole (cut to
    /// `updateLimit`): the newest assistant message with words. One that
    /// failed says why, if it said nothing else.
    static func lastPiMessage(_ data: Data) -> String? {
        for entry in AgentAnswer.entries(data) {
            guard let message = piMessage(entry), message["role"] as? String == "assistant" else { continue }
            let text = piText(message["content"])
            if !text.isEmpty { return cut(text) }
            if message["stopReason"] as? String == "error",
               let error = (message["errorMessage"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !error.isEmpty {
                return cut("Pi stopped with an error: " + error)
            }
        }
        return nil
    }

    /// What Pi is doing in its current turn, from a session file's tail: its
    /// latest step (an assistant message's last `toolCall`), when the file
    /// last moved, and what it has said since the user's last message. Pi
    /// writes each message whole as it ends, so a step shows once Pi has
    /// asked for it, and a reply being written shows once it is done.
    static func piActivity(_ data: Data) -> ClaudeActivity {
        var activity = ClaudeActivity()
        for entry in AgentAnswer.entries(data) {
            if activity.lastEntryAt == nil, entry["type"] as? String == "message",
               let at = AgentFiles.date(entry["timestamp"]) {
                activity.lastEntryAt = at
            }
            guard let message = piMessage(entry) else { continue }
            switch message["role"] as? String {
            case "user":
                return activity
            case "assistant":
                let blocks = message["content"] as? [[String: Any]] ?? []
                if activity.lastStep == nil, let call = blocks.last(where: { $0["type"] as? String == "toolCall" }) {
                    activity.lastStep = piStep(call)
                }
                if activity.messageThisTurn == nil {
                    let text = piText(blocks)
                    if !text.isEmpty { activity.messageThisTurn = cut(text) }
                }
            default:
                continue
            }
        }
        return activity
    }

    /// The conversation in a Pi session file, oldest first: the user's
    /// messages and Pi's words, a turn's pieces joined, without its tool
    /// calls, results, thinking or summaries. The file is read in order:
    /// a branch Pi left (`/tree`) is read as if it were part of the line.
    static func piMessages(_ data: Data) -> [SessionMessage] {
        var messages: [SessionMessage] = []
        for entry in Array(AgentAnswer.entries(data)).reversed() {
            guard let message = piMessage(entry) else { continue }
            let at = AgentFiles.date(entry["timestamp"])
            let text = piText(message["content"])
            guard !text.isEmpty else { continue }
            switch message["role"] as? String {
            case "user": messages.append(SessionMessage(at: at, fromUser: true, text: text))
            case "assistant": appendReply(text, at: at, to: &messages)
            default: continue
            }
        }
        return messages
    }

    /// A `message` entry's message.
    private static func piMessage(_ entry: [String: Any]) -> [String: Any]? {
        guard entry["type"] as? String == "message" else { return nil }
        return entry["message"] as? [String: Any]
    }

    /// A message's words: a string, or its `text` blocks.
    private static func piText(_ content: Any?) -> String {
        if let text = content as? String { return text.trimmingCharacters(in: .whitespacesAndNewlines) }
        return (content as? [[String: Any]] ?? [])
            .filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
            .joined(separator: "\n\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A tool call said the way a person would, by Pi's own tools.
    private static func piStep(_ call: [String: Any]) -> String {
        let arguments = call["arguments"] as? [String: Any] ?? [:]
        let file = (arguments["path"] as? String).map { ($0 as NSString).lastPathComponent }
        switch call["name"] as? String {
        case "read": return "reading " + (file ?? "a file")
        case "edit", "write": return "editing " + (file ?? "a file")
        case "bash": return "running a command"
        case "grep", "find": return "searching the files"
        case "ls": return "listing files"
        case let name?: return "using " + name
        case nil: return "using a tool"
        }
    }

    // MARK: - OpenCode

    // OpenCode keeps its conversations in its database, not a file: the
    // call reads them as lines of JSON made from it (`OpenCodeStore.
    // conversation`). A turn is a `user` message, an `assistant` message a
    // step (each with its `parts`: `text`, `reasoning`, `tool`), and an
    // `idle` message when it ends, whose `outcome` says how. `synthetic`
    // messages are OpenCode's own notes. Read from OpenCode 2.4.3's
    // database on 2026-12-14.

    /// OpenCode's last answer, whole (cut to `updateLimit`): the newest
    /// assistant step with words in the last turn. A turn that failed with
    /// none says why; one with neither has no answer, and an older turn's
    /// isn't taken for its.
    static func lastOpenCodeMessage(_ data: Data) -> String? {
        var error: String?
        for entry in AgentAnswer.entries(data) {
            switch entry["type"] as? String {
            case "assistant":
                let text = openCodeText(entry["parts"])
                if !text.isEmpty { return cut(text) }
                error = error ?? openCodeError(entry["message"])
            case "idle":
                error = error ?? openCodeError(entry["message"])
            case "user":
                return error.map { cut("OpenCode stopped with an error: " + $0) }
            default:
                continue
            }
        }
        return error.map { cut("OpenCode stopped with an error: " + $0) }
    }

    /// What OpenCode is doing in its current turn: its latest step (a step's
    /// last tool call), when its conversation last moved, and what it has
    /// said since the user's last message. A step is in the database as it
    /// is written, so this is as live as Claude Code's.
    static func openCodeActivity(_ data: Data) -> ClaudeActivity {
        var activity = ClaudeActivity()
        for entry in AgentAnswer.entries(data) {
            if activity.lastEntryAt == nil, let at = AgentFiles.date(entry["timestamp"]) {
                activity.lastEntryAt = at
            }
            switch entry["type"] as? String {
            case "user":
                return activity
            case "assistant":
                let parts = entry["parts"] as? [[String: Any]] ?? []
                if activity.lastStep == nil, let call = parts.last(where: { $0["type"] as? String == "tool" }) {
                    activity.lastStep = openCodeStep(call)
                }
                if activity.messageThisTurn == nil {
                    let text = openCodeText(parts)
                    if !text.isEmpty { activity.messageThisTurn = cut(text) }
                }
            default:
                continue
            }
        }
        return activity
    }

    /// The conversation, oldest first: the user's messages and OpenCode's
    /// words, a turn's steps joined, without its tools, reasoning or notes.
    static func openCodeMessages(_ data: Data) -> [SessionMessage] {
        var messages: [SessionMessage] = []
        for entry in Array(AgentAnswer.entries(data)).reversed() {
            let at = AgentFiles.date(entry["timestamp"])
            switch entry["type"] as? String {
            case "user":
                let text = ((entry["message"] as? [String: Any])?["text"] as? String ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { messages.append(SessionMessage(at: at, fromUser: true, text: text)) }
            case "assistant":
                let text = openCodeText(entry["parts"])
                if !text.isEmpty { appendReply(text, at: at, to: &messages) }
            default:
                continue
            }
        }
        return messages
    }

    /// A step's words: its `text` parts.
    private static func openCodeText(_ parts: Any?) -> String {
        (parts as? [[String: Any]] ?? [])
            .filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
            .joined(separator: "\n\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Why a step failed, from its message's `error`.
    private static func openCodeError(_ message: Any?) -> String? {
        let error = (message as? [String: Any])?["error"] as? [String: Any]
        let text = (error?["message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return text?.isEmpty == false ? text : nil
    }

    /// A tool call said the way a person would, by OpenCode's own tools.
    private static func openCodeStep(_ part: [String: Any]) -> String {
        let input = (part["state"] as? [String: Any])?["input"] as? [String: Any] ?? [:]
        let path = (input["path"] as? String) ?? (input["filePath"] as? String)
        let file = path.map { ($0 as NSString).lastPathComponent }
        switch part["name"] as? String {
        case "read": return "reading " + (file ?? "a file")
        case "edit", "write", "patch", "apply_patch", "multiedit": return "editing " + (file ?? "a file")
        case "shell", "bash": return "running a command"
        case "grep", "glob", "codesearch": return "searching the files"
        case "list", "ls": return "listing files"
        case "webfetch": return "reading a web page"
        case "websearch": return "searching the web"
        case "question": return "asking you a question"
        case "task": return "running a subagent"
        case let name?: return "using " + name
        case nil: return "using a tool"
        }
    }

    // MARK: - An agent too old for the call

    /// The call card's line for an agent too old to say what it is doing,
    /// which the call never sends to (`typing`, `.silent`), and its
    /// button: "Pi 0.82.1 can't take messages from a call." and "Update
    /// Pi". nil for an agent with no reporting at all (it is typed to, as
    /// before), one whose version can't be read, and one new enough
    /// (`ReportedStatus.outdated`).
    static func outdatedAgentLine(agent: String?, version: String?) -> (says: String, button: String)? {
        guard let reporter = ReportedStatus.outdated(agent: agent, version: version), let version else { return nil }
        return ("\(reporter.name) \(version) can't take messages from a call.", "Update \(reporter.name)")
    }

    /// The same for the mind, in each `<session_state>` note: so it says it
    /// once, when the user asks for something to be sent, rather than
    /// finding out from the refusal.
    static func outdatedAgentNote(agent: String?, version: String?) -> String? {
        guard let reporter = ReportedStatus.outdated(agent: agent, version: version), let version else { return nil }
        return "\(reporter.name) \(version) is too old to take messages from this call: it needs version \(reporter.since) or later. "
            + "If the user asks you to send it something, tell them once that \(reporter.name) needs updating first, "
            + "and that the card's warning shows how."
    }

    // MARK: - Shared

    /// The lines of a tail written at or after `since`: from the end back
    /// to the first line stamped before it, which ends the read (every
    /// agent appends in order). A line with no stamp is kept while the read
    /// goes on. What a turn's answer is read from (`VoiceCall.lastMessage`),
    /// so an answer older than the turn, the previous conversation's after
    /// a `/new` the call missed, is never read out: nothing is, and the
    /// banner's words are used instead. The same for Claude Code, Codex and
    /// Pi, each of which stamps every line `timestamp`, and OpenCode, whose
    /// lines are made with one (`OpenCodeStore.conversation`).
    static func tail(_ data: Data, since: Date) -> Data {
        var kept: [Data.SubSequence] = []
        for line in data.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: true).reversed() {
            if let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
               let date = AgentFiles.date(object["timestamp"]), date < since {
                break
            }
            kept.append(line)
        }
        return Data(kept.reversed().joined(separator: [UInt8(ascii: "\n")]))
    }

    /// An agent's words into the conversation: joined to its message just
    /// before when that was its too, as one turn's pieces.
    private static func appendReply(_ text: String, at: Date?, to messages: inout [SessionMessage]) {
        if let last = messages.last, !last.fromUser {
            messages[messages.count - 1] = SessionMessage(at: at ?? last.at, fromUser: false, text: last.text + "\n\n" + text)
        } else {
            messages.append(SessionMessage(at: at, fromUser: false, text: text))
        }
    }
}
