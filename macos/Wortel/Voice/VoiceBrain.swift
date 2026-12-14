import Foundation

/// The mind of a call (`VoiceCall`), on the user's own Claude subscription:
/// Claude Sonnet (`model`) through the `claude` command on this Mac, signed in as Claude Code is. One
/// headless process for the whole call, streaming both ways: each turn is a
/// line of JSON on its stdin, and the reply comes back as it is written
/// (`--input-format stream-json --output-format stream-json
/// --include-partial-messages`). The call's tools (`tools`) are served to
/// it by Wortel (`VoiceToolServer`).
///
/// Measured 2026-12-11 (`claude` 2.1.345, on Haiku 5.5, before Sonnet
/// became the default): first words 0.8 s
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
/// MCP servers or CLAUDE.md (an empty folder of its own), and saves no
/// session. It keeps the user's routing and opt-outs (a provider, a proxy,
/// a key, `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC`), from Wortel's
/// environment and the `env` block of Claude Code's settings, and nothing
/// that ties it to a session (`VoiceMindEnvironment`, 2026-12-14). Not
/// `--bare`: that mode only takes an API key.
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
    /// (`turnOf(toolCall:name:input:)`; 0 for none known), answered with its result.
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
    /// The routing of the agent running in the call's session, when one
    /// runs and the kernel says (`VoiceCall.agentRouting`), and the
    /// session's folder, for its project settings: both set before `start`.
    var agentEnvironment: [String: String]?
    var sessionFolder: String?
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
    /// What the next message opens with: a note carried from before (an
    /// interruption's, a new call's), then a thrown-away speculation's
    /// (`withdraw`), in that order.
    private var pendingNote = Notes()
    /// The carried note the last message sent opened with: a speculation
    /// thrown away takes its message with it, and the note goes again
    /// (`withdraw`).
    private var sentCarried: String?
    private struct Notes {
        var carried: String?
        var speculation: String?
        var text: String? {
            let both = [carried, speculation].compactMap { $0 }
            return both.isEmpty ? nil : both.joined(separator: "\n")
        }
    }
    /// The silent first turn (`warm`), and when it was sent; 0 for none.
    private var warmUpTurn = 0
    private var warmUpSentAt: Date?
    /// Tool calls the wanted reply's stream has said are starting
    /// (`onToolStarting`), and the turn they are of.
    private var toolStarts = (turn: 0, count: 0)
    /// Each `tool_use` block's id in the stream, and the turn whose stream
    /// it was in (`turnOf(toolCall:name:input:)`): every turn's, wanted or not, as a
    /// withdrawn turn's call is the one to tell apart.
    private var toolUseTurns: [String: Int] = [:]
    /// The `tool_use` blocks the running turn's stream has started, wanted
    /// or not, and how many of them a call without an id has claimed
    /// (`turnOf(toolCall:name:input:)`).
    private var streamTools = (turn: 0, started: 0, claimed: 0)
    /// The `tool_use` blocks of the turn whose stream is being read: its
    /// tool's name, its input as streamed (`input_json_delta`) and, once the
    /// block is complete, parsed, and whether an acting call without an id
    /// has claimed it (`turnOf(toolCall:name:input:)`). `openBlocks` maps a
    /// block's index in its message to it while it streams.
    private struct StreamBlock {
        let turn: Int
        let name: String
        var json = ""
        var input: [String: Any]?
        var claimed = false
    }
    private var streamBlocks: [StreamBlock] = []
    private var openBlocks: [Int: Int] = [:]

    /// The answers given to tool calls by their id, the latest 64, and the
    /// ids being answered now: a call that comes again with an id already
    /// answered (or being answered) gets the same answer, and nothing is
    /// done twice (`answer(toolCall:name:input:)`).
    private var answered: [String: String] = [:]
    private var answeredOrder: [String] = []
    private var answering: Set<String> = []
    /// Acting calls without an id that claimed a stream block, the latest
    /// 16: the block's turn, tool and input, and the answer once given. A
    /// call refused only because an identical call claimed that block gets
    /// that answer (`identicalAnswer`).
    private var claims: [(turn: Int, name: String, input: [String: Any], answer: String?)] = []

    /// The turn a tool call over the tool server belongs to: the one whose
    /// stream had the `tool_use` block it comes from (`toolUseId`), or 0
    /// when none did. The turn running when the call is read, as it was
    /// taken until 2026-12-11, can be the next one: the call travels over
    /// HTTP and the stream over a pipe, and when a turn is withdrawn and the
    /// next sent in one go (a speculation thrown away as the turn ends with
    /// other words), the withdrawn turn's `result` 4 to 15 ms after the
    /// interrupt can be read first, and its call, typing into Claude Code,
    /// was then the new turn's and wanted. A call whose block hasn't been
    /// read yet waits for it, as long as the stream may trail the call
    /// (`VoiceText.streamLeadLimit`; the stream led by 37 to 430 ms where
    /// measured), and is no turn's if it never comes.
    ///
    /// Without an id (a `claude` that sends none), the running turn, but
    /// only for a `tool_use` block its stream started that no call has
    /// claimed, waited for in the same way: the turn sent after a withdrawn
    /// one has started none when the withdrawn turn's call comes, as its
    /// own come no sooner than its first words. Not airtight: had it
    /// started one by then, the withdrawn call would take it. The stream's
    /// event for a turn whose result has been read can't be told from the
    /// next turn's by order alone (measured with a stand-in: the call came
    /// after the next turn's first event 30 times in 30).
    ///
    /// So since 2026-12-12 that is for reading tools only. An acting call
    /// without an id (`VoiceText.toolKind`) is the wanted turn's only if a
    /// complete block of that turn has the same tool and the same input,
    /// and no call has claimed it; otherwise it is no turn's, and refused.
    /// A withdrawn turn's call can then take the next turn's block only
    /// when that block asks for exactly the same thing, and the next
    /// turn's own call, finding its block claimed, is refused: what is done
    /// is what the wanted turn asked for, once.
    func turnOf(toolCall id: String?, name: String, input: [String: Any]) async -> Int {
        let began = Date()
        func waited() -> Bool { Date().timeIntervalSince(began) >= VoiceText.streamLeadLimit }
        if id == nil, VoiceText.toolKind(name) == .acting {
            // The input streams as JSON pieces: compared once its block is
            // complete, waited for as long as the stream may trail the call.
            func match() -> Int? {
                let wanted = wantedTurn
                guard wanted > 0 else { return nil }
                return streamBlocks.firstIndex { block in
                    block.turn == wanted && !block.claimed && Self.sameTool(block.name, name)
                        && block.input.map { NSDictionary(dictionary: $0).isEqual(to: input) } == true
                }
            }
            var found = match()
            while found == nil, !waited() {
                try? await Task.sleep(nanoseconds: 10_000_000)
                found = match()
            }
            guard let found else {
                VoiceAudio.log.notice("mind: an acting tool call with no id, and no block of the wanted turn with its tool and input, refused (tool ids missing)")
                return 0
            }
            streamBlocks[found].claimed = true
            claims.append((streamBlocks[found].turn, name, input, nil))
            if claims.count > 16 { claims.removeFirst(claims.count - 16) }
            VoiceAudio.log.notice("mind: an acting tool call with no id, matched to the wanted turn's block by its tool and input (tool ids missing)")
            return streamBlocks[found].turn
        }
        guard let id else {
            let running = runningTurn
            while running > 0, runningTurn == running, !waited(),
                  !(streamTools.turn == running && streamTools.started > streamTools.claimed) {
                try? await Task.sleep(nanoseconds: 10_000_000)
            }
            guard running > 0, streamTools.turn == running, streamTools.started > streamTools.claimed else {
                VoiceAudio.log.notice("mind: a reading tool call with no id and no block of its turn's to match, no turn's (tool ids missing)")
                return 0
            }
            streamTools.claimed += 1
            VoiceAudio.log.notice("mind: a reading tool call with no id, taken as the running turn's (tool ids missing)")
            return running
        }
        while toolUseTurns[id] == nil, !waited() {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        guard let turn = toolUseTurns[id] else {
            VoiceAudio.log.notice("mind: a tool call whose block never came in the stream, no turn's")
            return 0
        }
        return turn
    }

    /// The answer to a tool call over the tool server: its turn's
    /// (`turnOf`), given by `onTool`. A call with an id already answered,
    /// or being answered, gets that answer and does nothing (a client that
    /// sends a call twice); an acting call without an id refused only
    /// because an identical call claimed its block gets that call's answer
    /// (`identicalAnswer`). Either way the tool runs once and both calls
    /// hear what it did (review of 2026-12-12).
    private func answer(toolCall id: String?, name: String, input: [String: Any]) async -> String {
        if let id {
            while answering.contains(id) {
                try? await Task.sleep(nanoseconds: 10_000_000)
            }
            if let answer = answered[id] {
                VoiceAudio.log.notice("mind: a tool call with an id already answered, the same answer again, nothing done")
                return answer
            }
            answering.insert(id)
        }
        let turn = await turnOf(toolCall: id, name: name, input: input)
        let answer: String
        if turn > 0, turn == warmUpTurn {
            // The warm-up's: never run, whatever the tool.
            VoiceAudio.log.notice("mind: a tool call from the warm-up, refused")
            answer = "Not done: this is the warm-up, before the call."
        } else if turn == 0, id == nil, VoiceText.toolKind(name) == .acting,
                  let earlier = await identicalAnswer(name: name, input: input) {
            answer = earlier
        } else {
            answer = await onTool?(name, input, turn) ?? "The call has ended."
            if turn > 0, id == nil, let index = claims.firstIndex(where: {
                $0.turn == turn && $0.answer == nil && $0.name == name && NSDictionary(dictionary: $0.input).isEqual(to: input)
            }) {
                claims[index].answer = answer
            }
        }
        if let id {
            answering.remove(id)
            answered[id] = answer
            answeredOrder.append(id)
            if answeredOrder.count > 64 { answered[answeredOrder.removeFirst()] = nil }
        }
        return answer
    }

    /// For an acting call without an id that no block was left for: the
    /// answer of an identical call (tool and input) that claimed a block of
    /// the wanted turn, waited for while that call is still being answered
    /// (up to `VoiceText.identicalAnswerLimit`). Nil when there is none: the
    /// call is refused, as before. Refused, the turn's own call (or the
    /// withdrawn turn's, whichever came second) heard "not done" for what
    /// was done, and Claude said so (review of 2026-12-12).
    private func identicalAnswer(name: String, input: [String: Any]) async -> String? {
        let wanted = wantedTurn
        func claim() -> Int? {
            claims.lastIndex { $0.turn == wanted && $0.name == name && NSDictionary(dictionary: $0.input).isEqual(to: input) }
        }
        guard wanted > 0, claim() != nil else { return nil }
        let began = Date()
        while let index = claim(), claims[index].answer == nil,
              Date().timeIntervalSince(began) < VoiceText.identicalAnswerLimit {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        guard let index = claim(), let answer = claims[index].answer else { return nil }
        VoiceAudio.log.notice("mind: an acting tool call with no id, identical to one that ran for the wanted turn, given its answer, nothing done (tool ids missing)")
        return answer
    }

    /// Whether a block's tool, as the stream names it
    /// (`mcp__wortel__ask_agent`), is the tool a call names.
    private static func sameTool(_ streamed: String, _ called: String) -> Bool {
        streamed == called || streamed == "mcp__\(VoiceToolServer.name)__\(called)"
    }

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
            throw VoiceCallError("The claude command wasn't found, and the call runs on it. Install Claude Code, then call again.")
        }
        server.onTool = { [weak self] name, input, id in
            guard let self else { return "The call has ended." }
            return await self.answer(toolCall: id, name: name, input: input)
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
        process.environment = Self.environment(agent: agentEnvironment, folder: sessionFolder)
        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr
        // At the end of the output (the process exited or was ended) a
        // handler left set is called again at once, for ever: measured
        // 2026-12-12 in a scratch program, about 760,000 calls a second on
        // each pipe once the child had exited, the stdout one each sending
        // an empty block to the main queue, a core busy until the app quit.
        // Empty data is only ever the end, so the handler clears itself.
        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            // Its own capture: the outer closure's `self` is a captured var,
            // which a closure run elsewhere may not read (Swift 6).
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.received(data) }
            }
        }
        stderr.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            VoiceAudio.log.notice("mind: claude said on stderr: \(String(decoding: data, as: UTF8.self), privacy: .private)")
        }
        process.terminationHandler = { [weak self] process in
            let status = process.terminationStatus
            DispatchQueue.main.async { [weak self] in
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
        send(Self.stateNote(state) + takeNote() + text)
    }

    func sessionUpdate(_ text: String, state: String) {
        send(Self.stateNote(state) + takeNote() + "<session_update>\n\(text)\n</session_update>")
    }

    /// The note the message about to be sent opens with, and a line break,
    /// or nothing; what it carried is kept for `withdraw`.
    private func takeNote() -> String {
        let note = pendingNote.text
        sentCarried = pendingNote.carried
        pendingNote = Notes()
        return note.map { $0 + "\n" } ?? ""
    }

    /// A new call carrying on with this mind (`VoiceCall.keepMind`): said
    /// with whatever it is sent first.
    func newCall(_ note: String) {
        // After any note carried still waiting, and before a speculation's:
        // one thrown away as the last call ended left one (`withdraw`).
        carry(note)
    }

    /// A note for the mind, sent with the next message and never said:
    /// the call's language changed (`VoiceCall.chooseLanguage`).
    func carry(_ note: String) {
        pendingNote.carried = [pendingNote.carried, note].compactMap { $0 }.joined(separator: "\n")
    }

    func interrupt(heard: String, unsaid: String) {
        stopRunningTurn()
        wanted = 0
        replyText = ""
        // A note carried a moment before (the call-back called off as its
        // goodbye was talked over) goes with the turn, ahead of what was
        // heard; a thrown-away speculation's note does not.
        let interruption = VoiceText.interruptionNote(heard: heard, unsaid: unsaid)
        pendingNote = Notes(carried: [pendingNote.carried, interruption].compactMap { $0 }.joined(separator: "\n"))
    }

    /// The voice stopped its own reply, finished in the mind, at a
    /// sentence's end to tell a session update (`VoiceCall.breakIn`): the
    /// next message, the update, opens with what was said and what wasn't
    /// (`VoiceText.breakInNote`). Nothing runs to stop.
    func brokeIn(heard: String, unsaid: String) {
        replyText = ""
        let note = VoiceText.breakInNote(heard: heard, unsaid: unsaid)
        pendingNote.carried = [pendingNote.carried, note].compactMap { $0 }.joined(separator: "\n")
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
    ///
    /// The note the withdrawn message opened with (an interruption's, a new
    /// call's) goes again, in front: the mind is told to set that message
    /// aside, and with it what the note said. A second speculation thrown
    /// away replaces the first's note, as its message carried both.
    func withdraw(note: String) {
        stopRunningTurn()
        wanted = 0
        replyText = ""
        let carried = [sentCarried, pendingNote.carried].compactMap { $0 }
        pendingNote = Notes(carried: carried.isEmpty ? nil : carried.joined(separator: "\n"), speculation: note)
        sentCarried = nil
    }

    /// The user's turn is gone without being sent (dropped as echo, a mute
    /// or a pause, the call ended): a speculation's note that the turn goes on
    /// in the next message would be wrong there, so it becomes the note
    /// that the message was withdrawn.
    func turnDropped() {
        guard pendingNote.speculation != nil else { return }
        pendingNote.speculation = VoiceText.speculationNote(turnGoesOn: false)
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
            guard let inner = event["event"] as? [String: Any] else { return }
            // Whose stream this is, and whose tool calls, wanted or not: it
            // is the running turn's, as events and results come in order.
            let streamTurn = finished + 1
            let block = inner["content_block"] as? [String: Any]
            noteBlock(inner, turn: streamTurn)
            if inner["type"] as? String == "content_block_start", block?["type"] as? String == "tool_use" {
                if streamTools.turn != streamTurn { streamTools = (streamTurn, 0, 0) }
                streamTools.started += 1
                if let id = block?["id"] as? String {
                    toolUseTurns[id] = streamTurn
                    // A call comes within its turn; older entries are kept a while.
                    if toolUseTurns.count > 64 { toolUseTurns = toolUseTurns.filter { $0.value + 8 >= streamTurn } }
                }
            }
            guard finished + 1 == wanted else { return }
            if inner["type"] as? String == "content_block_start", block?["type"] as? String == "tool_use" {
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

    /// Keeps each `tool_use` block of the stream's turn with its input,
    /// for an acting call without an id (`turnOf(toolCall:name:input:)`).
    /// Only the turn being read: a call is its turn's or refused.
    private func noteBlock(_ event: [String: Any], turn: Int) {
        if streamBlocks.first.map({ $0.turn != turn }) ?? false {
            streamBlocks = []
            openBlocks = [:]
        }
        guard let index = event["index"] as? Int else { return }
        switch event["type"] as? String {
        case "content_block_start":
            openBlocks[index] = nil
            guard let block = event["content_block"] as? [String: Any], block["type"] as? String == "tool_use",
                  let name = block["name"] as? String else { return }
            streamBlocks.append(StreamBlock(turn: turn, name: name))
            openBlocks[index] = streamBlocks.count - 1
        case "content_block_delta":
            guard let at = openBlocks[index], let delta = event["delta"] as? [String: Any],
                  delta["type"] as? String == "input_json_delta",
                  let piece = delta["partial_json"] as? String else { return }
            streamBlocks[at].json += piece
        case "content_block_stop":
            guard let at = openBlocks.removeValue(forKey: index) else { return }
            // No pieces is no input: `{}`.
            let json = streamBlocks[at].json.isEmpty ? "{}" : streamBlocks[at].json
            streamBlocks[at].input = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]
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
    /// turned off. Timed against Haiku 5.5 (three turns each, 2026-12-11,
    /// `docs/decisions.md`), Haiku was not quicker to its first words; not
    /// yet in a call.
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

    /// Wortel's environment without anything that ties `claude` to a
    /// Claude Code session or a Wortel session, with the user's routing
    /// and opt-outs kept, from it and from Claude Code's own settings
    /// (`VoiceMindEnvironment`): the call's words go where their Claude
    /// Code's go.
    static func environment(agent: [String: String]?, folder: String?) -> [String: String] {
        let own = ProcessInfo.processInfo.environment
        let files = VoiceMindEnvironment.settingsFiles(environment: agent ?? own,
                                                       home: FileManager.default.homeDirectoryForCurrentUser,
                                                       folder: folder)
        return VoiceMindEnvironment.make(own: own, agent: agent,
                                         settings: VoiceMindEnvironment.settingsRouting(files: files))
    }
}

@available(macOS 26.0, *)
extension VoiceBrain {
    // MARK: Tools

    /// The live state of the session's agent, opening every message the
    /// mind gets. It names the agent each time: the user may start
    /// another during the call.
    static func stateNote(_ state: String) -> String {
        "<session_state>\(state)</session_state>\n"
    }


    static let askTool = "ask_agent"
    static let checkTool = "check_agent"
    static let searchTool = "search_this_call"
    static let endTool = "end_call"
    static let pauseTool = "pause_call"
    static let draftTool = "draft_for_agent"
    static let callBackTool = "call_back_when_done"
    static let readSessionTool = "read_agent_session"
    static let quietTool = "stay_quiet"

    static let tools: [[String: Any]] = [
        [
            "name": askTool,
            "description": """
                Send a message to the coding agent running in this session's terminal (the \
                <session_state> note names it: Claude Code, Codex, Pi or another), as if the user had \
                typed it and pressed Return. Use it for anything that needs the code, files, commands, \
                git or the web. Write the request in full, with what you know from the call, so it stands \
                on its own. Start it with "From the voice call:", so the agent knows the words were \
                spoken and heard by speech recognition, and write a name or a term you are not sure you \
                heard right as you heard it, saying so. The agent works in the background; \
                you'll get a session update when it finishes or needs something.
                """,
            "input_schema": [
                "type": "object",
                "properties": ["message": ["type": "string", "description": "The message for the agent."]],
                "required": ["message"],
                "additionalProperties": false,
            ],
        ],
        [
            "name": checkTool,
            "description": """
                The live state of the agent in this session, right now: working (for how long, and its \
                latest step), waiting for the user, or idle; and what it has said so far this turn, or \
                its last message, in full, once it is done. Call it before answering a question about \
                the agent's progress when the <session_state> note doesn't settle it.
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
                Type a message into the agent's input box in this session without sending it, so the \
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
                Hang up: end this call, at once. Use it when the user asks you to hang up or says they \
                are done, such as hang up, goodbye, or that's it for now. Call it straight away with \
                nothing said before it: no goodbye, no word that you are hanging up. The call ends the \
                moment you call it, in silence.
                """,
            "input_schema": [
                "type": "object",
                "properties": [:] as [String: Any],
                "additionalProperties": false,
            ],
        ],
        [
            "name": pauseTool,
            "description": """
                Pause the call, without ending it, until the user says a wake phrase, such as hey Claude \
                or wake up, or presses play on the call card. Use it when the user wants a break but to \
                keep the call, such as give me a minute, hold on, or pause. Tell them in a few words that \
                they can say hey Claude or press play to carry on; the call pauses once that has been \
                spoken. While paused nothing the user says reaches you, and an update from the agent \
                (finished, a question, an approval, an error) is told to you once they are back.
                """,
            "input_schema": [
                "type": "object",
                "properties": [:] as [String: Any],
                "additionalProperties": false,
            ],
        ],
        [
            "name": quietTool,
            "description": """
                Say nothing back. Only for what needs no answer: thanks, or an okay or got it that acknowledges \
                something you finished; a remark to themselves or to someone else in the room; thinking aloud. \
                Never when your last reply ended in a question or an offer, or you were waiting for their \
                go-ahead, or your last reply was cut off: then a short okay, yes or go on is their answer, and \
                you act on it. Write no words before or after it: your reply ends with it, nothing after it is \
                spoken, and the call goes on listening.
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
                Read back through the whole conversation with the agent in this session: the user's messages \
                to it and its replies, from the start, without its tool calls. With a query, the messages \
                that mention it; without one, the latest messages. Use it when the user asks what the agent \
                said or did earlier, what they asked it, or about anything older than its last message. \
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
                Hang up now and call the user back later: Wortel rings them when the agent in this session \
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
                as the user heard them, Wortel's session updates, and what you sent the agent. Use it \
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
