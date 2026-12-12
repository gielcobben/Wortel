#if DEBUG
import Foundation

/// The mind of a call (`VoiceCall`), on the user's own Claude subscription:
/// Claude Sonnet (`model`) through the `claude` command on this Mac, signed in as Claude Code is. One
/// headless process for the whole call, streaming both ways: each turn is a
/// line of JSON on its stdin, and the reply comes back as it is written
/// (`--input-format stream-json --output-format stream-json
/// --include-partial-messages`). The call's two tools are served to it by
/// Wortel (`VoiceToolServer`).
///
/// Measured 2026-12-11 (`claude` 2.1.345, Haiku 5.5): first words 0.8 s
/// after the first turn was sent, process start included, and 0.3 s on the
/// next; with a tool call in the turn, about 1 s.
///
/// `claude` keeps the conversation, so an interrupted reply can't be
/// rewritten to what was heard. It is
/// stopped (a `control_request` of subtype `interrupt`), `claude` keeps the
/// text it had written, and the next message opens with what was heard
/// (`VoiceText.interruptionNote`). And a turn can't be taken back: words the
/// user carried on with go in the next message.
///
/// The process gets no built-in tools, none of the user's settings, plugins,
/// MCP servers or CLAUDE.md (an empty folder of its own), saves no session,
/// and never sees an API key from the environment, so it is the
/// subscription that answers. Not `--bare`: that mode only takes an API key.
@available(macOS 26.0, *)
@MainActor
final class VoiceBrain {
    var onText: ((String) -> Void)?
    var onReplyDone: (() -> Void)?
    var onError: ((String) -> Void)?
    /// The wanted reply is starting a tool call: the words before it are
    /// all in (`onText`), and the call itself follows over the tool server.
    var onToolStarting: (() -> Void)?
    /// A tool call: its name, its input, and the turn it belongs to
    /// (`runningTurn` when it came; 0 for none), answered with its result.
    var onTool: ((String, [String: Any], Int) async -> String)?
    /// Every turn sent has its `result`: nothing runs or waits in `claude`,
    /// so a speculation may start (`VoiceCall.speculate` starts one only
    /// then, as a turn queued behind another can't be stopped reliably).
    var onIdle: (() -> Void)?

    private let system: String
    private let server = VoiceToolServer()
    private var process: Process?
    private var input: FileHandle?
    private var folder: URL?
    private var pending = Data()
    private var ending = false

    /// Turns written to the process, and turns it has finished (`result`).
    /// It takes them in order, so the one it is working on is `finished + 1`.
    private var sent = 0
    private var finished = 0
    /// The turn whose reply is wanted; 0 when none is (it was interrupted,
    /// or it is done). Output of any other turn is dropped.
    private var wanted = 0
    private var replyText = ""
    private var pendingNote: String?
    /// The silent first turn (`warm`), and when it was sent; 0 for none.
    private var warmUpTurn = 0
    private var warmUpSentAt: Date?
    /// Tool calls the wanted reply's stream has said are starting
    /// (`onToolStarting`), and the turn they are of.
    private var toolStarts = (turn: 0, count: 0)

    /// How many of `turn`'s tool calls its stream has said are starting.
    /// A call over the tool server can come before its own start in the
    /// stream (`VoiceCall.mayAct` waits for it).
    func toolStarts(of turn: Int) -> Int {
        toolStarts.turn == turn ? toolStarts.count : 0
    }

    var isResponding: Bool { wanted != 0 && finished < wanted }
    /// The turn whose reply is still wanted, or 0 when none is.
    var wantedTurn: Int { isResponding ? wanted : 0 }
    /// Whether the reply to `turn` is still wanted: not interrupted, taken
    /// back, cancelled or replaced by a newer turn.
    func isWanted(_ turn: Int) -> Bool { turn > 0 && turn == wantedTurn }
    /// The turn `claude` is working on: it takes them in order, so the one
    /// after the last it finished; 0 when it has none. A tool call that
    /// comes in belongs to it.
    var runningTurn: Int { finished < sent ? finished + 1 : 0 }
    /// The process is still there to talk to.
    var isAlive: Bool { process?.isRunning == true && input != nil }
    /// Something has been said to it: a mind worth carrying on with. The
    /// warm-up doesn't count.
    var hasTalked: Bool { sent > (warmUpTurn > 0 ? 1 : 0) }

    init(system: String) {
        self.system = system
    }

    // MARK: Start and end

    /// Starts the tool server and the process. Fails with words to say when
    /// `claude` isn't there; a sign-in problem comes back on the first turn.
    func start() async throws {
        guard let claude = Self.findClaude() else {
            throw VoiceCallError("The claude command wasn't found, so the call can't use your Claude subscription. Install Claude Code, or turn off Use your Claude subscription in Settings, Voice, to use an API key.")
        }
        server.onTool = { [weak self] name, input in
            guard let self else { return "The call has ended." }
            // Read as the call comes in, before anything waits.
            let turn = self.runningTurn
            // The warm-up's: never run, whatever the tool.
            if turn > 0, turn == self.warmUpTurn {
                VoiceAudio.log.notice("mind: a tool call from the warm-up, refused")
                return "Not done: this is the warm-up, before the call."
            }
            return await self.onTool?(name, input, turn) ?? "The call has ended."
        }
        try await server.start()

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("wortel-voice-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        self.folder = folder

        let process = Process()
        process.executableURL = claude
        process.currentDirectoryURL = folder
        process.arguments = [
            "-p",
            "--input-format", "stream-json",
            "--output-format", "stream-json",
            "--include-partial-messages",
            "--verbose",
            "--model", Self.model,
            "--effort", "low",
            "--tools", "",
            "--setting-sources", "",
            "--strict-mcp-config",
            "--mcp-config", server.mcpConfig,
            "--allowedTools", Self.joinedTools,
            "--no-session-persistence",
            "--system-prompt", system,
        ]
        process.environment = Self.environment()
        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr
        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.received(data) }
            }
        }
        stderr.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            VoiceAudio.log.notice("mind: claude said on stderr: \(String(decoding: data, as: UTF8.self), privacy: .private)")
        }
        process.terminationHandler = { [weak self] process in
            let status = process.terminationStatus
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.exited(status: status) }
            }
        }
        let began = Date()
        try process.run()
        self.process = process
        self.input = stdin.fileHandleForWriting
        // Found, and nothing more: its path holds the user's name.
        VoiceAudio.log.notice("mind: local claude found and started in \(VoiceListener.ms(Date().timeIntervalSince(began)), privacy: .public) (\(Self.model, privacy: .public))")
    }

    func end() {
        ending = true
        wanted = 0
        server.stop()
        try? input?.close()
        input = nil
        let process = self.process
        self.process = nil
        // Closing stdin ends it; a moment later, it is made to.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            if process?.isRunning == true { process?.terminate() }
        }
        if let folder { try? FileManager.default.removeItem(at: folder) }
        folder = nil
    }

    // MARK: Turns

    /// A silent first turn, sent as soon as the process is up, so the
    /// user's first is as quick as a later one. Measured 2026-12-11
    /// (`claude` 2.1.346, Sonnet 5.5, the call's prompt and tools): the
    /// process had its tool server connected 0.15 s after the spawn, before
    /// any turn, yet left idle for 3 s it still took 0.86 and 1.9 s to the
    /// first words of its first turn with a cold prompt cache (0.74 s
    /// warm), against 0.62 to 0.79 s for every second turn, and 0.68 s for
    /// a turn after a warm-up. Not the process's start, then: the first
    /// request, and only a turn makes it. The reply isn't wanted (`wanted`
    /// stays as it is), so nothing of it is heard, shown, timed or put in
    /// the call's record, and its tool calls are refused before they reach
    /// the call.
    ///
    /// A turn of the user's sent while it runs doesn't stop it, as a send
    /// stops any other turn (`stopRunningTurn`): it waits behind it.
    /// Measured 2026-12-11 with `claude` 2.1.346: a warm-up interrupted 0.1
    /// or 0.5 s after the spawn gave one `result` per message, but the
    /// message after it was answered "ok", as a warm-up; queued behind a
    /// running warm-up instead, it got its own answer ("Four.") 1.38 s after
    /// it was sent, 0.54 s of that waiting for the warm-up to end. A turn
    /// taken back while it waits there runs anyway, unheard: its acting
    /// tools are refused, as it isn't wanted.
    func warm() {
        guard sent == 0, isAlive else { return }
        sent += 1
        warmUpTurn = sent
        warmUpSentAt = Date()
        write(["type": "user", "message": ["role": "user", "content": Self.warmUpMessage]])
    }

    /// What the warm-up says; the system prompt tells the mind what it is.
    static let warmUpMessage = "<warmup/>"

    func userSaid(_ text: String, state: String) {
        var content = text
        if let note = pendingNote {
            content = note + "\n" + text
            pendingNote = nil
        }
        send(Self.stateNote(state) + content)
    }

    func sessionUpdate(_ text: String, state: String) {
        var note = ""
        if let pending = pendingNote {
            note = pending + "\n"
            pendingNote = nil
        }
        send(Self.stateNote(state) + note + "<session_update>\n\(text)\n</session_update>")
    }

    /// A new call carrying on with this mind (`VoiceCall.keepMind`): said
    /// with whatever it is sent first.
    func newCall(_ note: String) {
        // After any note still waiting: a speculation thrown away as the
        // last call ended left one (`withdraw`).
        pendingNote = [pendingNote, note].compactMap { $0 }.joined(separator: "\n")
    }

    func interrupt(heard: String, unsaid: String) {
        stopRunningTurn()
        wanted = 0
        replyText = ""
        pendingNote = VoiceText.interruptionNote(heard: heard, unsaid: unsaid)
    }

    /// The user carried on talking before the reply was heard. The turn is
    /// already in `claude`'s conversation and can't be taken back: it is
    /// treated as an interruption before anything was heard, so the user's
    /// next words go in the next message with a note.
    func dropReply() {
        interrupt(heard: "", unsaid: replyText)
    }

    /// A speculation thrown away (`VoiceCall.abandonSpeculation`): stopped
    /// if it is still running, no longer wanted, and the next message opens
    /// with `note` (`VoiceText.speculationNote`). Its turn was the running
    /// one when it was sent (`VoiceCall` sends one only when nothing else
    /// runs), so the interrupt reaches it, as a barge-in's does. Measured
    /// 2026-12-11 (`claude` 2.1.346): its `result` comes within 20 ms of
    /// the interrupt, and a second interrupt written straight after, as the
    /// turn's own send does when it follows at once, is answered
    /// `still_queued: []` and leaves the next message answered as usual.
    func withdraw(note: String) {
        stopRunningTurn()
        wanted = 0
        replyText = ""
        pendingNote = note
    }

    func cancel() {
        stopRunningTurn()
        wanted = 0
    }

    private func send(_ text: String) {
        // A process that has gone (`exited`, or one that died before the
        // call was wired to hear it) would take nothing, and the turn would
        // wait for ever.
        guard isAlive else {
            VoiceAudio.log.error("mind: a turn for a claude process that has stopped")
            wanted = 0
            onError?(Self.stoppedMessage)
            return
        }
        // Anything still running is stopped first. The stop and the new
        // turn go down the same pipe in that order, so the stop can't land
        // on the new turn.
        stopRunningTurn()
        sent += 1
        wanted = sent
        replyText = ""
        write(["type": "user", "message": ["role": "user", "content": text]])
    }

    private func stopRunningTurn() {
        // Never the warm-up: a message after an interrupted warm-up was
        // answered as one (`warm`). What is sent waits behind it instead.
        guard finished < sent, finished + 1 != warmUpTurn else { return }
        write(["type": "control_request", "request_id": UUID().uuidString, "request": ["subtype": "interrupt"]])
    }

    private func write(_ object: [String: Any]) {
        guard let input, var data = try? JSONSerialization.data(withJSONObject: object) else { return }
        data.append(UInt8(ascii: "\n"))
        do {
            try input.write(contentsOf: data)
        } catch {
            VoiceAudio.log.error("mind: couldn't write to claude: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Output

    private func received(_ data: Data) {
        guard !data.isEmpty else { return }
        pending.append(data)
        while let newline = pending.firstIndex(of: UInt8(ascii: "\n")) {
            let line = pending[pending.startIndex..<newline]
            pending.removeSubrange(pending.startIndex...newline)
            guard let event = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any] else { continue }
            handle(event)
        }
    }

    private func handle(_ event: [String: Any]) {
        switch event["type"] as? String {
        case "stream_event":
            guard finished + 1 == wanted, let inner = event["event"] as? [String: Any] else { return }
            if inner["type"] as? String == "content_block_start",
               (inner["content_block"] as? [String: Any])?["type"] as? String == "tool_use" {
                // Measured 2026-12-11: this comes 37 to 430 ms before the
                // tool call reaches `VoiceToolServer`, the words before it
                // already streamed.
                toolStarts = (wanted, toolStarts.turn == wanted ? toolStarts.count + 1 : 1)
                onToolStarting?()
                return
            }
            guard inner["type"] as? String == "content_block_delta",
                  let delta = inner["delta"] as? [String: Any],
                  delta["type"] as? String == "text_delta",
                  let text = delta["text"] as? String else { return }
            replyText += text
            onText?(text)
        case "result":
            // More results than turns sent can't be right: one is a turn's.
            // Counted, it would put every later reply one turn off and drop
            // them all, so it is left out. Never seen; a guard, not a fix.
            guard finished < sent else {
                VoiceAudio.log.notice("mind: a result with no turn waiting for it, ignored")
                return
            }
            finished += 1
            // Last, after the reply's own callbacks below.
            defer { if finished == sent { onIdle?() } }
            if finished == warmUpTurn, let at = warmUpSentAt {
                // Times and token counts only: whether the cache was filled.
                let usage = event["usage"] as? [String: Any]
                let written = usage?["cache_creation_input_tokens"] as? Int ?? -1
                let read = usage?["cache_read_input_tokens"] as? Int ?? -1
                VoiceAudio.log.notice("mind: warm-up done in \(VoiceListener.ms(Date().timeIntervalSince(at)), privacy: .public) (\(event["subtype"] as? String ?? "-", privacy: .public), cache written \(written, privacy: .public), read \(read, privacy: .public))")
            }
            guard finished == wanted else { return }
            wanted = 0
            if event["is_error"] as? Bool == true {
                let message = (event["result"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                    ?? "The reply stopped (\(event["subtype"] as? String ?? "error"))."
                onError?(message)
            } else {
                onReplyDone?()
            }
        default:
            break
        }
    }

    private func exited(status: Int32) {
        guard !ending else { return }
        VoiceAudio.log.error("mind: claude exited with status \(status, privacy: .public)")
        process = nil
        input = nil
        wanted = 0
        onError?(Self.stoppedMessage)
    }

    static let stoppedMessage = "The claude process behind the call stopped. End the call and start it again."


    /// The model the voice runs on: Claude Sonnet 5.5 unless the Voice
    /// tab in Settings says otherwise (`VoiceSettings.model`). Sonnet since
    /// 2026-12-11, asked for once the call ran on the user's subscription:
    /// stronger than Haiku, and quicker than Opus, whose thinking can't be
    /// turned off. Not timed against Haiku in a call yet.
    static var model: String { VoiceSettings.model }
    static var modelName: String { VoiceSettings.modelName(model) }

    // MARK: Finding claude

    private static var joinedTools: String {
        VoiceToolServer.allowedTools.joined(separator: ",")
    }

    /// `claude` on the PATH Wortel inherited from the login shell, then where
    /// its installers put it.
    static func findClaude() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let path = ProcessInfo.processInfo.environment["PATH"]?.split(separator: ":").map(String.init) ?? []
        let places = path + ["\(home)/.local/bin", "\(home)/.claude/local", "/opt/homebrew/bin", "/usr/local/bin"]
        for place in places {
            let candidate = URL(fileURLWithPath: place).appendingPathComponent("claude")
            if FileManager.default.isExecutableFile(atPath: candidate.path) { return candidate }
        }
        return nil
    }

    /// Wortel's environment without anything that would point `claude` at
    /// an API key, another provider, or a Claude Code session it runs in:
    /// the subscription it is signed in with answers.
    static func environment() -> [String: String] {
        ProcessInfo.processInfo.environment.filter { name, _ in
            !(name.hasPrefix("ANTHROPIC_") || name.hasPrefix("CLAUDE_CODE_") || name == "CLAUDECODE")
        }
    }
}

@available(macOS 26.0, *)
extension VoiceBrain {
    // MARK: Tools

    /// Claude Code's live state, opening every message the mind gets.
    static func stateNote(_ state: String) -> String {
        "<session_state>\(state)</session_state>\n"
    }


    static let askTool = "ask_claude_code"
    static let checkTool = "check_claude_code"
    static let searchTool = "search_this_call"
    static let endTool = "end_call"
    static let sleepTool = "sleep"
    static let draftTool = "draft_for_claude_code"
    static let callBackTool = "call_back_when_done"
    static let readSessionTool = "read_claude_code_session"

    static let tools: [[String: Any]] = [
        [
            "name": askTool,
            "description": """
                Send a message to Claude Code, the coding agent running in this session's terminal, \
                as if the user had typed it and pressed Return. Use it for anything that needs the \
                code, files, commands, git or the web. Write the request in full, with what you know \
                from the call, so it stands on its own. Claude Code works in the background; \
                you'll get a session update when it finishes or needs something.
                """,
            "input_schema": [
                "type": "object",
                "properties": ["message": ["type": "string", "description": "The message for Claude Code."]],
                "required": ["message"],
                "additionalProperties": false,
            ],
        ],
        [
            "name": checkTool,
            "description": """
                Claude Code's live state in this session, right now: working (for how long, and its \
                latest step), waiting for the user, or idle; and what it has said so far this turn, or \
                its last message, in full, once it is done. Call it before answering a question about \
                Claude Code's progress when the <session_state> note doesn't settle it.
                """,
            "input_schema": [
                "type": "object",
                "properties": [:] as [String: Any],
                "additionalProperties": false,
            ],
        ],
        [
            "name": draftTool,
            "description": """
                Type a message into Claude Code's input box in this session without sending it, so the \
                user can read it, change it and send it themselves with Return. Use it when the user asks \
                you to draft, write down or prepare a message rather than send it. Anything already in the \
                box stays, and this goes after it.
                """,
            "input_schema": [
                "type": "object",
                "properties": ["message": ["type": "string", "description": "The text to type."]],
                "required": ["message"],
                "additionalProperties": false,
            ],
        ],
        [
            "name": endTool,
            "description": """
                Hang up: end this call. Use it when the user says they are done, such as goodbye, that's \
                it for now, or hang up. Say a short goodbye in the same reply; the call ends once it has \
                been spoken. If the user talks over the goodbye, the call stays open.
                """,
            "input_schema": [
                "type": "object",
                "properties": [:] as [String: Any],
                "additionalProperties": false,
            ],
        ],
        [
            "name": sleepTool,
            "description": """
                Go quiet and stop listening for turns until the user says a wake phrase, such as hey \
                Claude or wake up, without ending the call. Use it when the user wants a break but to keep \
                the call, such as give me a minute, hold on, or mute. Tell them in a few words how to wake \
                you; you go to sleep once that has been spoken. While asleep nothing the user says reaches \
                you; an update from Claude Code (finished, a question, an approval, an error) wakes you, \
                and you tell the user.
                """,
            "input_schema": [
                "type": "object",
                "properties": [:] as [String: Any],
                "additionalProperties": false,
            ],
        ],
        [
            "name": readSessionTool,
            "description": """
                Read back through the whole conversation in this session's Claude Code: the user's messages \
                to it and its replies, from the start, without its tool calls. With a query, the messages \
                that mention it; without one, the latest messages. Use it when the user asks what Claude \
                Code said or did earlier, what they asked it, or about anything older than its last message. \
                It is for you to read; tell the user the gist.
                """,
            "input_schema": [
                "type": "object",
                "properties": [
                    "query": ["type": "string", "description": "Words to look for, such as a topic, a file or an error."],
                    "last": ["type": "integer", "description": "How many messages: the latest ones without a query (default 6), the most matches with one (default 8)."],
                ],
                "additionalProperties": false,
            ],
        ],
        [
            "name": callBackTool,
            "description": """
                Hang up now and call the user back later: Wortel rings them when Claude Code in this session \
                finishes its turn, asks a question, needs an approval or stops with an error. Use it when the \
                user asks to be called back, or wants to go away and hear when the work is done. Say a short \
                goodbye that says you'll call, in the same reply; the call ends once it has been spoken. The \
                microphone is off until they answer.
                """,
            "input_schema": [
                "type": "object",
                "properties": [:] as [String: Any],
                "additionalProperties": false,
            ],
        ],
        [
            "name": searchTool,
            "description": """
                Search what has been said in this call so far: the user's words, your own replies as far \
                as the user heard them, Wortel's session updates, and what you sent Claude Code. Use it \
                when the user asks whether something came up earlier in the call, or what was said about \
                it, rather than answering from memory. Only this call is kept, and the one before it if \
                this call carried on from it within 30 minutes. With no \
                query it gives the latest of the call.
                """,
            "input_schema": [
                "type": "object",
                "properties": ["query": ["type": "string", "description": "The words to look for, such as a topic or a name."]],
                "additionalProperties": false,
            ],
        ],
    ]
}
#endif
