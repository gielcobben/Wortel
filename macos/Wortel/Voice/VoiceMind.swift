import Foundation
import os

/// One engine of a call's mind, as the call (`VoiceBrain`) sees it: start
/// it, send it a message, stop the turn it is on, end it, and hear what it
/// writes as `VoiceMindEvent`s. Claude Code (`ClaudeMind`), Pi (`PiMind`)
/// and Codex (`CodexMind`); which one a call gets is `VoiceMinds.choose`.
///
/// What every one keeps to, so the call can't tell them apart: one process
/// for the call; each message sent ends in one `turnDone`, in the order
/// sent, whether it ran, was stopped or failed; `interrupt` stops only the
/// turn running, whose `turnDone` still comes; a message sent while one
/// runs waits behind it.
@available(macOS 26.0, *)
@MainActor
protocol VoiceMind: AnyObject {
    var onEvent: ((VoiceMindEvent) -> Void)? { get set }
    /// The process ended without being asked to, with its status.
    var onExit: ((Int32) -> Void)? { get set }
    var isAlive: Bool { get }
    func start(_ setup: VoiceMindSetup) async throws
    func send(_ text: String)
    func interrupt()
    func stop()
}

/// What a mind is started with.
struct VoiceMindSetup {
    let executable: URL
    let system: String
    /// The tool server (`VoiceToolServer`): its URL, its token, the
    /// `--mcp-config` Claude Code takes, and the tools' names.
    let url: String
    let token: String
    let mcpConfig: String
    let tools: [String]
    /// Nil: the agent's own default.
    let model: String?
    /// The call's folder, removed when it ends: the engine's own files go
    /// in it, and its working folder (`work`), empty, inside it.
    let folder: URL
    var work: URL { folder.appendingPathComponent("work") }
    /// Wortel's environment, and that of the agent running in the session
    /// when the kernel gave it (`VoiceCall.agentEnvironment`), whole: each
    /// engine takes what it may of it (`VoiceMindEnvironment`).
    let own: [String: String]
    let agent: [String: String]?
    /// The session's agent is this engine: its credentials are this
    /// engine's own to use.
    let agentIsThis: Bool
}

// MARK: The process

/// A mind's process: started with its pipes, read a JSON object a line,
/// written to the same way, and ended by closing its stdin, then made to.
@available(macOS 26.0, *)
@MainActor
final class VoiceMindProcess {
    private let label: String
    private var process: Process?
    private var input: FileHandle?
    private var lines = VoiceMindLines()
    private var ending = false
    var onObject: (([String: Any]) -> Void)?
    var onExit: ((Int32) -> Void)?

    init(label: String) { self.label = label }

    /// Every mind's process still running, one being ended included, with
    /// its stdin.
    private static var running: [pid_t: (process: Process, input: FileHandle)] = [:]

    /// Wortel is quitting: every mind ended here and now, as the timers of
    /// `end` won't fire any more, and the calls' folders removed after them.
    /// Asked first (its stdin closed), so a login refresh in its last
    /// moment is still written through the folder's links; made to after a
    /// second, killed half a second later. Waits only while one runs.
    static func endAllForQuit() {
        for mind in running.values { try? mind.input.close() }
        func wait(_ seconds: TimeInterval) -> [Process] {
            let until = Date().addingTimeInterval(seconds)
            var left = running.values.map(\.process).filter(\.isRunning)
            while !left.isEmpty, Date() < until {
                usleep(20_000)
                left = left.filter(\.isRunning)
            }
            return left
        }
        wait(1).forEach { $0.terminate() }
        wait(0.5).forEach { kill($0.processIdentifier, SIGKILL) }
        VoiceCallFolders.removeAll()
    }

    var isAlive: Bool { process?.isRunning == true && input != nil }

    func run(_ executable: URL, arguments: [String], environment: [String: String], in folder: URL) throws {
        let process = Process()
        process.executableURL = executable
        process.currentDirectoryURL = folder
        process.arguments = arguments
        process.environment = environment
        let stdin = VoiceMindLaunch.inputPipe(), stdout = Pipe(), stderr = Pipe()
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
        let label = self.label
        stderr.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            VoiceAudio.log.notice("mind: \(label, privacy: .public) said on stderr: \(String(decoding: data, as: UTF8.self), privacy: .private)")
        }
        process.terminationHandler = { [weak self] process in
            let status = process.terminationStatus
            let pid = process.processIdentifier
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    Self.running[pid] = nil
                    self?.exited(status: status)
                }
            }
        }
        try process.run()
        self.process = process
        input = stdin.fileHandleForWriting
        Self.running[process.processIdentifier] = (process, stdin.fileHandleForWriting)
    }

    func write(_ object: [String: Any]) {
        guard let input, var data = try? JSONSerialization.data(withJSONObject: object) else { return }
        data.append(UInt8(ascii: "\n"))
        do {
            try input.write(contentsOf: data)
        } catch {
            VoiceAudio.log.error("mind: couldn't write to \(self.label, privacy: .public): \(error.localizedDescription, privacy: .private)")
        }
    }

    /// Closing stdin ends each engine; a moment later, it is made to
    /// (SIGTERM), and one that still hasn't ended a moment after that is
    /// killed (review of 1d8df1b2: a mind that ignores SIGTERM would
    /// outlive the call, holding the user's login).
    func end() {
        ending = true
        try? input?.close()
        input = nil
        guard let process else { return }
        self.process = nil
        Self.stop(process, after: 1, grace: 2)
    }

    /// SIGTERM `after` seconds, SIGKILL `grace` seconds later, each only to
    /// a process still running.
    static func stop(_ process: Process, after: TimeInterval, grace: TimeInterval) {
        let pid = process.processIdentifier
        DispatchQueue.main.asyncAfter(deadline: .now() + after) {
            guard process.isRunning else { return }
            process.terminate()
            DispatchQueue.main.asyncAfter(deadline: .now() + grace) {
                if process.isRunning { kill(pid, SIGKILL) }
            }
        }
    }

    private func received(_ data: Data) {
        for object in lines.append(data) { onObject?(object) }
    }

    private func exited(status: Int32) {
        guard !ending else { return }
        VoiceAudio.log.error("mind: \(self.label, privacy: .public) exited with status \(status, privacy: .public)")
        process = nil
        input = nil
        onExit?(status)
    }
}

// MARK: Claude Code

/// `claude -p` with stream-json both ways, as the call ran from the start
/// (`VoiceBrain`'s notes have the measurements). It queues a message sent
/// while one runs itself, and stops the running turn on a
/// `control_request` of subtype `interrupt`.
///
/// No built-in tools, none of the user's settings, plugins, MCP servers or
/// CLAUDE.md (an empty folder of its own), and no session saved. It keeps
/// the user's routing and opt-outs (a provider, a proxy, a key,
/// `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC`), from Wortel's environment,
/// the session agent's and the `env` block of Claude Code's settings, and
/// nothing that ties it to a session (`VoiceMindEnvironment`). Not
/// `--bare`: that mode only takes an API key.
@available(macOS 26.0, *)
@MainActor
final class ClaudeMind: VoiceMind {
    var onEvent: ((VoiceMindEvent) -> Void)?
    var onExit: ((Int32) -> Void)?
    private let process = VoiceMindProcess(label: "claude")
    private var parser = ClaudeStreamParser()

    var isAlive: Bool { process.isAlive }

    func start(_ setup: VoiceMindSetup) async throws {
        process.onObject = { [weak self] object in
            guard let self else { return }
            for event in parser.parse(object) { onEvent?(event) }
        }
        process.onExit = { [weak self] status in self?.onExit?(status) }
        let own = setup.own
        let files = VoiceMindEnvironment.settingsFiles(environment: own, home: FileManager.default.homeDirectoryForCurrentUser)
        // Any agent's routing, as before: `agentRouting` takes a route
        // only when that environment names one for Claude Code.
        let environment = VoiceMindEnvironment.make(own: own, agent: VoiceMindEnvironment.agentRouting(setup.agent),
                                                    settings: VoiceMindEnvironment.settingsRouting(files: files))
        // A file readable by the user alone, not the JSON on the command
        // line, where `ps` showed the token (review of 1d8df1b2).
        let config = setup.folder.appendingPathComponent(VoiceMindLaunch.claudeConfigName)
        try VoiceMindLaunch.writePrivate(Data(setup.mcpConfig.utf8), to: config)
        let arguments = VoiceMindLaunch.claude(system: setup.system, mcpConfig: config.path,
                                               tools: setup.tools, model: setup.model)
        try process.run(setup.executable, arguments: arguments, environment: environment, in: setup.work)
    }

    func send(_ text: String) {
        process.write(["type": "user", "message": ["role": "user", "content": text]])
    }

    func interrupt() {
        process.write(["type": "control_request", "request_id": UUID().uuidString, "request": ["subtype": "interrupt"]])
    }

    func stop() { process.end() }
}

// MARK: Pi

/// `pi --mode rpc` (`VoiceMindLaunch.pi`): a `prompt` per turn, `abort` to
/// stop one, and `agent_settled` for its end. Pi refuses a prompt while it
/// runs, so turns wait their turn here (`VoiceMindQueue`). Measured
/// 2026-12-14 with Pi 1.10.0 on the user's default model: first words
/// 0.7 to 1 s after a prompt, about 2 s to the answer of a turn with a
/// tool call; an abort settles the turn (`aborted: true`) before Pi
/// answers the abort itself.
///
/// It is the user's Pi as they set it up (the owner, 2026-12-14): an
/// agent folder of the call's own mirroring theirs (`VoiceMindLaunch.
/// makePiAgentDir`: their login, packages, extensions and settings), their
/// shell's environment (`VoiceMindEnvironment.pi`), and none of their MCP
/// servers, which Pi would otherwise start.
@available(macOS 26.0, *)
@MainActor
final class PiMind: VoiceMind {
    var onEvent: ((VoiceMindEvent) -> Void)?
    var onExit: ((Int32) -> Void)?
    private let process = VoiceMindProcess(label: "pi")
    private var parser = PiRPCParser()
    private var queue = VoiceMindQueue()
    /// Whether Pi has read input: it answered the readiness probe (`start`).
    /// Until then a prompt is held, not written.
    private var gate = PiStartGate()
    private var watchdog: Task<Void, Never>?

    /// How long Pi may take to start reading input before the call gives up
    /// on it. A normal start is one or two seconds; a package that connects
    /// to a server first may take longer.
    nonisolated(unsafe) static var startLimit: Duration = .seconds(30)

    /// What a turn says when Pi never started reading input.
    static let notReadyMessage = "Pi didn\u{2019}t finish starting, so the call can\u{2019}t think. One of its extensions may be waiting for an answer. End the call and start it again."

    var isAlive: Bool { process.isAlive }

    func start(_ setup: VoiceMindSetup) async throws {
        process.onObject = { [weak self] object in self?.received(object) }
        // A Pi given up on is ended by `gaveUp`, whose turn already says why
        // (`notReadyMessage`): its exit is not told as well, or the person
        // hears "stopped" on top of it.
        process.onExit = { [weak self] status in
            guard let self, !gate.hasFailed else { return }
            onExit?(status)
        }
        let extensionFile = setup.folder.appendingPathComponent("wortel-voice.ts")
        try VoiceMindLaunch.piExtension.write(to: extensionFile, atomically: true, encoding: .utf8)
        let shell = await Self.shellEnvironment(setup.agentIsThis ? setup.agent : nil, own: setup.own)
        let agentDir = setup.folder.appendingPathComponent("pi-agent")
        try VoiceMindLaunch.makePiAgentDir(agentDir, user: VoiceMindEnvironment.userPiAgentDir(
            own: setup.own, agent: shell, home: FileManager.default.homeDirectoryForCurrentUser))
        let environment = VoiceMindEnvironment.pi(shell: shell, agentDir: agentDir.path,
                                                  folder: setup.executable.deletingLastPathComponent().path,
                                                  url: setup.url, token: setup.token)
        let arguments = VoiceMindLaunch.pi(system: setup.system, agentDir: agentDir.path,
                                           extensionPath: extensionFile.path, model: setup.model)
        try process.run(setup.executable, arguments: arguments, environment: environment, in: setup.work)
        // Pi reads no input until its extensions have started, and one that
        // waits for an answer it can't get keeps it from ever doing so
        // (measured 2026-12-14, Pi 1.10.0). Its answer to this says input
        // is being read; the first prompt waits for it.
        process.write(VoiceMindLaunch.piReadyProbe)
        watchdog = Task { [weak self] in
            try? await Task.sleep(for: Self.startLimit)
            guard !Task.isCancelled else { return }
            self?.gaveUp()
        }
    }

    /// Pi never answered the probe: nothing a call sends would be read.
    private func gaveUp() {
        guard gate.gaveUp() else { return }
        VoiceAudio.log.error("mind: pi never started reading input, stopped")
        process.end()
        if queue.running {
            onEvent?(.turnDone(error: Self.notReadyMessage, cache: nil))
            if let next = queue.finished() { prompt(next) }
        }
    }

    /// The environment Pi has when the user types `pi` in a new terminal:
    /// their login shell's. Only when the shell didn't answer, that of the
    /// Pi running in the session (`agent`, given only when it is Pi), else
    /// Wortel's. The session's Pi's is not taken first, as it is for the
    /// other engines: a `pi` that is a wrapper setting up a provider made
    /// that environment for the Pi behind it, and it need not be the
    /// shell's. Measured 2026-12-15 on such a Mac: the session Pi's lacked
    /// the folder of a tool the wrapper runs first, and the call's Pi, the
    /// wrapper again, exited in 10 ms (`docs/voice-call.md`, "The
    /// wrapper's own environment").
    static func shellEnvironment(_ agent: [String: String]?, own: [String: String]) async -> [String: String] {
        let shell = await VoiceMinds.loginShellEnvironment()
        if shell == nil {
            VoiceAudio.log.notice("mind: the login shell gave no environment, Pi gets \(agent == nil ? "Wortel's" : "the session Pi's", privacy: .public)")
        }
        return VoiceMindEnvironment.piShell(shell, agent: agent, own: own)
    }

    func send(_ text: String) {
        if let now = queue.send(text) { prompt(now) }
    }

    /// An abort before Pi has started the run (`agent_start`) is lost:
    /// measured 2026-12-14, a prompt aborted as soon as it was written was
    /// answered in full. So it waits for the run's start.
    func interrupt() {
        guard queue.interrupt() else { return }
        if runStarted { abort() }
    }

    func stop() {
        watchdog?.cancel()
        process.end()
    }

    /// The running prompt's run has started.
    private var runStarted = false

    private func abort() {
        queue.stopWanted = false
        process.write(["type": "abort"])
    }

    private func prompt(_ text: String) {
        runStarted = false
        switch gate.prompt(text) {
        case .write(let text):
            process.write(["type": "prompt", "message": text])
        case .hold:
            break
        case .fail:
            onEvent?(.turnDone(error: Self.notReadyMessage, cache: nil))
            if let next = queue.finished() { prompt(next) }
        }
    }

    private func received(_ object: [String: Any]) {
        if VoiceMindLaunch.isPiReady(object) {
            guard !gate.isReady else { return }
            let held = gate.becameReady()
            watchdog?.cancel()
            if let held { prompt(held) }
            return
        }
        if object["type"] as? String == "extension_ui_request" {
            if let reply = VoiceMindLaunch.piUIAnswer(object) {
                // Fixed words only: what an extension asked may be anything.
                VoiceAudio.log.notice("mind: a Pi extension asked the user something, declined")
                process.write(reply)
            }
            return
        }
        if object["type"] as? String == "agent_start" {
            runStarted = true
            if queue.stopWanted { abort() }
        }
        for event in parser.parse(object) {
            onEvent?(event)
            if case .turnDone = event, let next = queue.finished() { prompt(next) }
        }
    }
}

// MARK: Codex

/// `codex app-server` (`VoiceMindLaunch.codex`): JSON-RPC over stdio, an
/// ephemeral thread whose developer instructions are the system prompt,
/// `turn/start` per turn and `turn/interrupt` to stop one. Codex takes one
/// turn at a time, so turns wait here (`VoiceMindQueue`).
///
/// It runs on a `CODEX_HOME` of the call's own, as the app-server has no
/// way to leave the user's config out: their login (`auth.json`, linked,
/// never copied, so a refreshed token lands in their own file) and the
/// lines of their `config.toml` that say how Codex reaches its model
/// (`VoiceMindLaunch.makeCodexHome`). A login kept in the keychain can't
/// be used (`VoiceMindLaunch.codexSignIn`): the call then doesn't start on
/// Codex (`VoiceMinds.choose`). Measured 2026-12-14 with Codex 0.174.0:
/// first words 0.8 to 1.2 s after a turn was sent, 2.8 s for the first
/// turn of a thread.
@available(macOS 26.0, *)
@MainActor
final class CodexMind: VoiceMind {
    var onEvent: ((VoiceMindEvent) -> Void)?
    var onExit: ((Int32) -> Void)?
    private let process = VoiceMindProcess(label: "codex")
    private var parser = CodexAppServerParser()
    private var queue = VoiceMindQueue()
    private var nextId = 0
    private var waiting: [Int: CheckedContinuation<[String: Any], Error>] = [:]
    private var thread: String?

    var isAlive: Bool { process.isAlive }

    func start(_ setup: VoiceMindSetup) async throws {
        try open(setup)
        let started = try await request("thread/start", VoiceMindLaunch.codexThread(
            system: setup.system, folder: setup.work.path, model: setup.model))
        guard let thread = (started["thread"] as? [String: Any])?["id"] as? String else {
            throw VoiceCallError("Codex didn\u{2019}t start the call\u{2019}s conversation.")
        }
        self.thread = thread
    }

    /// The process, its own `CODEX_HOME`, and the app-server's handshake.
    private func open(_ setup: VoiceMindSetup) throws {
        process.onObject = { [weak self] object in self?.received(object) }
        process.onExit = { [weak self] status in
            guard let self else { return }
            failWaiting("Codex stopped.")
            onExit?(status)
        }
        let own = setup.own
        let agent = setup.agentIsThis ? setup.agent : nil
        let home = setup.folder.appendingPathComponent("codex-home")
        let user = VoiceMindEnvironment.userCodexHome(own: own, agent: agent, home: FileManager.default.homeDirectoryForCurrentUser)
        let routing = try VoiceMindLaunch.makeCodexHome(home, user: user)
        let environment = VoiceMindEnvironment.codex(own: own, agent: agent, variables: routing.variables, home: home.path,
                                                     folder: setup.executable.deletingLastPathComponent().path,
                                                     token: setup.token)
        try process.run(setup.executable, arguments: VoiceMindLaunch.codex(url: setup.url, tools: setup.tools),
                        environment: environment, in: setup.work)
        // Written now, in order: the app-server takes its requests in turn,
        // so the first one waited for after it is answered after it. Its
        // own answer is let go (no one waits on its id).
        nextId += 1
        process.write(["id": nextId, "method": "initialize", "params": VoiceMindLaunch.codexInitialize])
        process.write(["method": "initialized", "params": [:] as [String: Any]])
    }

    /// Why the user's Codex can't sign in for a call, or nil when it can
    /// (`VoiceMindLaunch.codexSignIn`): their config and login as the
    /// call's home would take them, and the environment it would get.
    static func signInProblem(own: [String: String], agent: [String: String]?) -> String? {
        let user = VoiceMindEnvironment.userCodexHome(own: own, agent: agent, home: FileManager.default.homeDirectoryForCurrentUser)
        let config = VoiceMindEnvironment.readSettings(user.appendingPathComponent("config.toml"))
            .map { String(decoding: $0, as: UTF8.self) } ?? ""
        let routing = VoiceMindLaunch.codexRouting(userConfig: config)
        let environment = VoiceMindEnvironment.codex(own: own, agent: agent, variables: routing.variables, home: "",
                                                     folder: "/", token: "")
        return VoiceMindLaunch.codexSignIn(routing: routing,
                                           hasLoginFile: FileManager.default.fileExists(atPath: user.appendingPathComponent("auth.json").path),
                                           environment: environment)
    }

    func send(_ text: String) {
        if let now = queue.send(text) { startTurn(now) }
    }

    func interrupt() {
        guard queue.interrupt() else { return }
        stopRunning()
    }

    func stop() {
        failWaiting("The call ended.")
        process.end()
    }

    private func startTurn(_ text: String) {
        guard let thread else {
            onEvent?(.turnDone(error: "Codex isn\u{2019}t ready. End the call and start it again.", cache: nil))
            if let next = queue.finished() { startTurn(next) }
            return
        }
        nextId += 1
        parser.turnRequests.insert(nextId)
        process.write(["id": nextId, "method": "turn/start", "params": VoiceMindLaunch.codexTurn(thread: thread, text: text)])
    }

    /// `turn/interrupt` once the running turn's id is known: asked for
    /// before it was, it is sent as soon as it is (`received`).
    private func stopRunning() {
        guard queue.stopWanted, let thread, let turn = parser.runningTurn else { return }
        queue.stopWanted = false
        nextId += 1
        process.write(["id": nextId, "method": "turn/interrupt", "params": ["threadId": thread, "turnId": turn]])
    }

    private func request(_ method: String, _ params: [String: Any]) async throws -> [String: Any] {
        nextId += 1
        let id = nextId
        process.write(["id": id, "method": method, "params": params])
        return try await withCheckedThrowingContinuation { continuation in
            waiting[id] = continuation
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
                MainActor.assumeIsolated {
                    self?.waiting.removeValue(forKey: id)?.resume(throwing: VoiceCallError("Codex didn\u{2019}t answer in time."))
                }
            }
        }
    }

    private func failWaiting(_ message: String) {
        let all = waiting
        waiting = [:]
        for continuation in all.values { continuation.resume(throwing: VoiceCallError(message)) }
    }

    private func received(_ object: [String: Any]) {
        let output = parser.parse(object)
        for reply in output.replies { process.write(reply) }
        if let response = output.response, let continuation = waiting.removeValue(forKey: response.id) {
            if let error = response.error {
                continuation.resume(throwing: VoiceCallError("Codex couldn\u{2019}t start the call: \(error)"))
            } else {
                continuation.resume(returning: response.result ?? [:])
            }
        }
        if queue.stopWanted { stopRunning() }
        for event in output.events {
            onEvent?(event)
            if case .turnDone = event, let next = queue.finished() { startTurn(next) }
        }
    }

    /// Codex's models, from a short-lived app-server on a home made as a
    /// call's is: those it offers the user, by name. Empty when it
    /// couldn't say.
    static func models(executable: URL, own: [String: String], agent: [String: String]?) async -> [VoiceMindModel] {
        let folder = VoiceCallFolders.new("wortel-voice-models-")
        defer { VoiceCallFolders.removeOnceEnded(folder) }
        let mind = CodexMind()
        do {
            try FileManager.default.createDirectory(at: folder.appendingPathComponent("work"), withIntermediateDirectories: true)
            try mind.open(VoiceMindSetup(executable: executable, system: "", url: "http://127.0.0.1:9/mcp", token: "",
                                         mcpConfig: "", tools: [], model: nil, folder: folder, own: own, agent: agent,
                                         agentIsThis: agent != nil))
            let result = try await mind.request("model/list", [:])
            mind.stop()
            return VoiceMindModels.codex(fromList: result)
        } catch {
            mind.stop()
            VoiceAudio.log.notice("mind: Codex's models couldn't be read: \(error.localizedDescription, privacy: .private)")
            return []
        }
    }
}

// MARK: OpenCode

/// `opencode serve --stdio` (`VoiceMindLaunch.openCodeArguments`): a server
/// of the call's own, spoken to over HTTP on 127.0.0.1 with a password of
/// the call's, one session (`POST /api/session`) whose agent the call's
/// config defines, a prompt per turn (`/prompt`), `/interrupt` to stop one,
/// and the reply read from its event stream (`OpenCodeEventParser`).
/// OpenCode steers a prompt sent while one runs into the running turn, so
/// turns wait here (`VoiceMindQueue`). Asked to stop before the run has
/// started, it stops it as soon as it has, as Pi's does.
///
/// Its home is the call's own (`VoiceMindEnvironment.openCode`), with one
/// thing of the user's: their database, opened where it is, because
/// OpenCode keeps its login there, beside its conversations, and a copy
/// would have kept a refreshed token from them. So the call's conversation
/// is written there while the call lasts, and deleted when the call ends
/// (`stop`), or, if Wortel didn't get to, at its next launch
/// (`sweepLeftovers`, when a trace says one may be there) or by the next
/// OpenCode call (`sweep`), each deleting only what is surely a call's own
/// (`VoiceMindLaunch.openCodeLeftovers`). It is held in one folder of
/// Wortel's (`workFolder`), empty,
/// so all of them are one project in OpenCode, away from the user's own,
/// rather than one per call. (Archived at its start, it was found not
/// archived after a turn, 2026-12-14, so it no longer is.)
@available(macOS 26.0, *)
@MainActor
final class OpenCodeMind: VoiceMind {
    var onEvent: ((VoiceMindEvent) -> Void)?
    var onExit: ((Int32) -> Void)?
    private let process = VoiceMindProcess(label: "opencode")
    private var parser = OpenCodeEventParser()
    private var queue = VoiceMindQueue()
    private var base: URL?
    private var password = ""
    private var session: String?
    private var events: Task<Void, Never>?
    /// The requests, one after the other, in the order they were made: a
    /// prompt and the interrupt after it must reach OpenCode in that order.
    private var chain: Task<Void, Never>?
    private var announced: CheckedContinuation<URL, Error>?
    private var ending = false

    /// The sessions of the OpenCode minds running in this run of Wortel,
    /// which `sweep` leaves alone (a mind kept for a session's next call
    /// may still be using its own), each with its database.
    private static var live: [String: String] = [:]
    /// Minds between writing their trace and adding their session to
    /// `live`: no trace is forgotten while one is.
    private static var starting = 0

    var isAlive: Bool { process.isAlive }

    func start(_ setup: VoiceMindSetup) async throws {
        let agent = setup.agentIsThis ? setup.agent : nil
        let home = FileManager.default.homeDirectoryForCurrentUser
        guard let database = VoiceMindEnvironment.userOpenCodeDatabase(own: setup.own, agent: agent, home: home) else {
            throw VoiceCallError(VoiceMindLaunch.openCodeSignedOutMessage)
        }
        let work = try Self.workFolder()
        let folder = setup.folder.appendingPathComponent("opencode")
        try Self.makeHome(folder)
        let prompt = folder.appendingPathComponent(VoiceMindLaunch.openCodePromptName)
        try VoiceMindLaunch.writePrivate(Data(setup.system.utf8), to: prompt)
        let config = folder.appendingPathComponent(VoiceMindLaunch.openCodeConfigName)
        let routing = Self.routing(own: setup.own)
        try VoiceMindLaunch.writePrivate(VoiceMindLaunch.openCodeConfig(promptFile: prompt.path, url: setup.url,
                                                                       work: work.path, routing: routing), to: config)
        password = Self.newPassword()
        let environment = VoiceMindEnvironment.openCode(own: setup.own, agent: agent, home: folder.path, database: database.path,
                                                        config: config.path, password: password,
                                                        folder: setup.executable.deletingLastPathComponent().path,
                                                        token: setup.token)
        try await launch(setup.executable, environment: environment, in: work)
        try await listen()
        // The trace is written before the conversation is made, so a quit
        // or a crash from here on is swept at the next launch.
        Self.starting += 1
        defer { Self.starting -= 1 }
        Self.remember(VoiceMindLaunch.OpenCodeTrace(database: database.path, executable: setup.executable.path))
        await sweep(work: work.path)
        try await waitForAgent()
        var body: [String: Any] = ["agent": VoiceMindLaunch.openCodeAgent, "title": VoiceMindLaunch.openCodeTitle]
        if let model = setup.model.flatMap(VoiceMindLaunch.openCodeModel) {
            body["model"] = ["providerID": model.provider, "id": model.model]
        }
        let created = try object(await call("POST", "/api/session", body))
        guard let info = created["data"] as? [String: Any], let id = info["id"] as? String else {
            throw VoiceCallError("OpenCode didn\u{2019}t start the call\u{2019}s conversation.")
        }
        Self.live[id] = database.path
        session = id
        parser.session = id
        guard info["agent"] as? String == VoiceMindLaunch.openCodeAgent else {
            throw VoiceCallError("OpenCode didn\u{2019}t start the call\u{2019}s conversation with its instructions.")
        }
    }

    func send(_ text: String) {
        if let now = queue.send(text) { prompt(now) }
    }

    func interrupt() {
        guard queue.interrupt() else { return }
        if parser.running { stopRunning() }
    }

    /// The conversation is deleted, then the server's stdin closed, which
    /// ends it (`VoiceMindProcess.end` makes sure).
    func stop() {
        ending = true
        events?.cancel()
        events = nil
        announced?.resume(throwing: VoiceCallError("The call ended."))
        announced = nil
        guard let id = session else { return process.end() }
        session = nil
        parser.session = nil
        let database = Self.live.removeValue(forKey: id)
        let process = self.process
        Task { @MainActor in
            let deleted = (try? await self.call("DELETE", "/api/session/\(id)", nil, timeout: 2)) != nil
            process.end()
            // Not deleted, the trace stays for the next launch's sweep.
            if deleted, let database { Self.forgetIfIdle(database) }
        }
    }

    // MARK: Turns

    private func prompt(_ text: String) {
        guard let id = session else {
            onEvent?(.turnDone(error: "OpenCode isn\u{2019}t ready. End the call and start it again.", cache: nil))
            if let next = queue.finished() { prompt(next) }
            return
        }
        inOrder { [weak self] in
            guard let self else { return }
            let before = parser.executions
            do {
                _ = try await call("POST", "/api/session/\(id)/prompt", ["text": text])
            } catch {
                // Never taken, so no execution will end it: end it here.
                // An answer that failed or timed out after OpenCode took
                // the message has an execution, which ends the turn itself.
                guard !ending, !parser.running, parser.executions == before else { return }
                onEvent?(.turnDone(error: "OpenCode didn\u{2019}t take the message. Say it again.", cache: nil))
                if let next = queue.finished() { prompt(next) }
            }
        }
    }

    /// Stops the running execution. OpenCode can answer that nothing was
    /// running (`interrupted: false`) just as one starts or ends: asked
    /// again, a tenth of a second apart, while that execution still runs
    /// (measured 2026-12-14: one stop in two runs was lost without this).
    private func stopRunning() {
        guard queue.stopWanted, let id = session else { return }
        queue.stopWanted = false
        let execution = parser.executions
        inOrder { [weak self] in
            for attempt in 0..<20 {
                guard let self, self.parser.running, self.parser.executions == execution else { return }
                let answer = try? self.object(await self.call("POST", "/api/session/\(id)/interrupt", [:]))
                if answer?["interrupted"] as? Bool != false { return }
                VoiceAudio.log.notice("mind: opencode had nothing to stop yet (try \(attempt + 1, privacy: .public))")
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
    }

    private func received(_ event: [String: Any]) {
        let events = parser.parse(event)
        if parser.running, queue.stopWanted { stopRunning() }
        for event in events {
            onEvent?(event)
            if case .turnDone = event, let next = queue.finished() { prompt(next) }
        }
    }

    // MARK: The server

    /// `opencode serve` started in `work`, and where it listens once it
    /// says (`base`).
    private func launch(_ executable: URL, environment: [String: String], in work: URL) async throws {
        process.onObject = { [weak self] object in self?.announce(object) }
        process.onExit = { [weak self] status in
            guard let self else { return }
            announced?.resume(throwing: VoiceCallError("OpenCode stopped."))
            announced = nil
            onExit?(status)
        }
        try process.run(executable, arguments: VoiceMindLaunch.openCodeArguments, environment: environment, in: work)
        base = try await withCheckedThrowingContinuation { continuation in
            announced = continuation
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
                MainActor.assumeIsolated {
                    self?.announced?.resume(throwing: VoiceCallError("OpenCode didn\u{2019}t start in time."))
                    self?.announced = nil
                }
            }
        }
    }

    /// The server's one line on stdout: where it listens.
    private func announce(_ object: [String: Any]) {
        guard let text = object["url"] as? String, let url = URL(string: text),
              url.host == "127.0.0.1" || url.host == "localhost" else { return }
        announced?.resume(returning: url)
        announced = nil
    }

    /// The event stream, open before anything is asked of the session, so
    /// nothing of its first turn is missed.
    private func listen() async throws {
        guard let base else { return }
        var request = URLRequest(url: base.appendingPathComponent("api/event"))
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 7 * 24 * 3600
        let (bytes, response) = try await Self.urlSession.bytes(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw VoiceCallError("OpenCode didn\u{2019}t open its event stream.")
        }
        events = Task { [weak self] in
            do {
                for try await line in bytes.lines {
                    guard let event = OpenCodeEventParser.event(inLine: line) else { continue }
                    self?.received(event)
                }
            } catch {}
        }
    }

    /// The call's agent is in OpenCode's list once its config has loaded,
    /// which takes a moment after the server is up: a session made before
    /// it would start on OpenCode's own agent (measured 2026-12-14).
    private func waitForAgent() async throws {
        for _ in 0..<100 {
            if let list = try? object(await call("GET", "/api/agent", nil))["data"] as? [[String: Any]],
               list.contains(where: { $0["id"] as? String == VoiceMindLaunch.openCodeAgent }) { return }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        throw VoiceCallError("OpenCode didn\u{2019}t take the call\u{2019}s instructions.")
    }

    /// Conversations a call left in the user's database (Wortel quit or
    /// crashed before `stop` deleted it), deleted: only those that are
    /// surely a call's own and no mind's still running here
    /// (`VoiceMindLaunch.openCodeLeftovers`). Whether nothing of a call's
    /// is left: the list was read, every one found was deleted, and none
    /// was too new to be.
    @discardableResult
    private func sweep(work: String) async -> Bool {
        var components = URLComponents()
        components.queryItems = [URLQueryItem(name: "directory", value: work), URLQueryItem(name: "limit", value: "100")]
        guard let query = components.percentEncodedQuery,
              let list = try? object(await call("GET", "/api/session?" + query, nil))["data"] as? [[String: Any]] else { return false }
        let found = VoiceMindLaunch.openCodeLeftovers(list, work: work, live: Set(Self.live.keys), now: Date())
        var clean = found.waiting == 0
        for id in found.delete {
            if (try? await call("DELETE", "/api/session/\(id)", nil)) != nil {
                VoiceAudio.log.notice("mind: deleted a conversation an OpenCode call left behind")
            } else {
                clean = false
            }
        }
        return clean
    }

    // MARK: Leftovers at launch

    /// A conversation Wortel quit or crashed before deleting, swept at its
    /// next launch rather than at the next OpenCode call, which may be
    /// never: for each trace (`VoiceMindLaunch.OpenCodeTrace`), a server of
    /// its own on that database with the OpenCode that wrote it, the same
    /// strict sweep, and the trace forgotten once nothing is left. Without
    /// a trace nothing runs, so a Mac that never called with OpenCode, or
    /// whose calls ended well, pays one missing file. Run off the launch
    /// path (`AppDelegate`): every wait here is a process's or a request's.
    /// The project OpenCode keeps for the call's folder stays: 2.4.3's API
    /// deletes conversations, not projects, and the row holds only the
    /// folder's path.
    static func sweepLeftovers() async {
        for trace in traces() {
            guard FileManager.default.fileExists(atPath: trace.database) else {
                // No database, no conversation in it.
                forgetIfIdle(trace.database)
                continue
            }
            guard let executable = await VoiceMinds.runnable(.opencode, at: URL(fileURLWithPath: trace.executable)) else {
                VoiceAudio.log.notice("mind: an OpenCode call's leftover waits: its OpenCode can't run now")
                continue
            }
            if await OpenCodeMind().sweepAlone(executable: executable, database: URL(fileURLWithPath: trace.database)) {
                forgetIfIdle(trace.database)
            }
        }
    }

    /// `sweep` on a server started for it alone: the call's folder, a home
    /// made as a call's is, the user's database, no tool server and no
    /// model asked anything.
    private func sweepAlone(executable: URL, database: URL) async -> Bool {
        let folder = VoiceCallFolders.new("wortel-voice-home-")
        defer {
            ending = true
            process.end()
            VoiceCallFolders.removeOnceEnded(folder)
        }
        do {
            let work = try Self.workFolder()
            try Self.makeHome(folder)
            let config = folder.appendingPathComponent(VoiceMindLaunch.openCodeConfigName)
            try VoiceMindLaunch.writePrivate(Data(#"{"share":"disabled"}"#.utf8), to: config)
            password = Self.newPassword()
            let environment = VoiceMindEnvironment.openCode(own: ProcessInfo.processInfo.environment, agent: nil, home: folder.path,
                                                            database: database.path, config: config.path, password: password,
                                                            folder: executable.deletingLastPathComponent().path, token: "")
            try await launch(executable, environment: environment, in: work)
            return await sweep(work: work.path)
        } catch {
            VoiceAudio.log.notice("mind: an OpenCode call's leftover couldn't be swept: \(error.localizedDescription, privacy: .private)")
            return false
        }
    }

    private static var tracesFile: URL { DataDirectory.file("voice-opencode-leftovers.json") }

    private static func traces() -> [VoiceMindLaunch.OpenCodeTrace] {
        VoiceMindLaunch.openCodeTraces(in: try? Data(contentsOf: tracesFile))
    }

    private static func remember(_ trace: VoiceMindLaunch.OpenCodeTrace) {
        save(VoiceMindLaunch.openCodeTraces(traces(), adding: trace))
    }

    /// `database`'s trace gone, unless a mind here is still writing to it
    /// or about to.
    private static func forgetIfIdle(_ database: String) {
        guard starting == 0, !live.values.contains(database) else { return }
        save(traces().filter { $0.database != database })
    }

    private static func save(_ traces: [VoiceMindLaunch.OpenCodeTrace]) {
        guard !traces.isEmpty else {
            try? FileManager.default.removeItem(at: tracesFile)
            return
        }
        guard let data = try? JSONEncoder().encode(traces) else { return }
        do {
            try VoiceMindLaunch.writePrivate(data, to: tracesFile)
        } catch {
            VoiceAudio.log.error("mind: OpenCode's trace couldn't be written: \(error.localizedDescription, privacy: .private)")
        }
    }

    private var authorization: String {
        "Basic " + Data("\(VoiceMindLaunch.openCodeUser):\(password)".utf8).base64EncodedString()
    }

    /// Only 127.0.0.1, so no proxy and nothing kept.
    private static let urlSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = [:]
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        return URLSession(configuration: configuration)
    }()

    /// One request to the server, its body JSON, its answer's bytes.
    private func call(_ method: String, _ path: String, _ body: [String: Any]?, timeout: TimeInterval = 20) async throws -> Data {
        guard let base, let url = URL(string: base.absoluteString.trimmingSuffix("/") + path) else {
            throw VoiceCallError("OpenCode isn\u{2019}t ready.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await Self.urlSession.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw VoiceCallError("OpenCode answered \(status).")
        }
        return data
    }

    private func object(_ data: Data) throws -> [String: Any] {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw VoiceCallError("OpenCode answered something unexpected.")
        }
        return object
    }

    private func inOrder(_ work: @escaping @MainActor () async -> Void) {
        let previous = chain
        chain = Task { @MainActor in
            await previous?.value
            await work()
        }
    }

    // MARK: Files

    /// The folder every OpenCode call is held in: empty, the user's alone,
    /// and Wortel's (its bundle in the name, so a development build's calls
    /// are its own). Its links followed (`/var` is `/private/var`), as
    /// OpenCode names it: the sweep and the permission go by that name.
    static func workFolder() throws -> URL {
        let name = OpenCodeStore.voiceFolderPrefix + (Bundle.main.bundleIdentifier ?? "wortel")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // `realpath`, not `resolvingSymlinksInPath`, which takes `/private`
        // off again.
        guard let real = realpath(folder.path, nil) else { return folder }
        defer { free(real) }
        return URL(fileURLWithPath: String(cString: real), isDirectory: true)
    }

    /// The call's OpenCode home: its four folders, the user's alone.
    private static func makeHome(_ folder: URL) throws {
        for name in ["", "config", "data", "state", "cache"] {
            try FileManager.default.createDirectory(at: folder.appendingPathComponent(name), withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        }
    }

    /// The user's routing, from their own config files.
    static func routing(own: [String: String]) -> [String: Any] {
        let files = VoiceMindEnvironment.userOpenCodeConfigs(own: own, home: FileManager.default.homeDirectoryForCurrentUser)
        return VoiceMindLaunch.openCodeRouting(configs: files.compactMap(VoiceMindEnvironment.readSettings))
    }

    private static func newPassword() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            return UUID().uuidString + UUID().uuidString
        }
        return Data(bytes).base64EncodedString()
    }

    // MARK: Asked of OpenCode, not of a call

    /// `opencode <arguments> --standalone`, as a call's OpenCode would run:
    /// a home made as a call's is, the user's database and routing, and a
    /// private server of its own for the one command (without
    /// `--standalone` it asks the user's background service, or starts one).
    /// Run in the call's folder (`workFolder`): OpenCode keeps a project
    /// for every folder it is run in, even for `auth list`, and a folder of
    /// its own each time left one behind each time (measured 2026-12-14).
    private static func run(_ arguments: [String], executable: URL, own: [String: String],
                            agent: [String: String]?) async -> GitService.CommandResult? {
        let folder = VoiceCallFolders.new("wortel-voice-home-")
        defer { VoiceCallFolders.remove(folder) }
        guard let database = VoiceMindEnvironment.userOpenCodeDatabase(own: own, agent: agent,
                                                                       home: FileManager.default.homeDirectoryForCurrentUser),
              let work = try? workFolder(), (try? makeHome(folder)) != nil else { return nil }
        let config = folder.appendingPathComponent(VoiceMindLaunch.openCodeConfigName)
        let routing = (try? JSONSerialization.data(withJSONObject: routing(own: own))) ?? Data("{}".utf8)
        guard (try? VoiceMindLaunch.writePrivate(routing, to: config)) != nil else { return nil }
        let environment = VoiceMindEnvironment.openCode(own: own, agent: agent, home: folder.path, database: database.path,
                                                        config: config.path, password: newPassword(),
                                                        folder: executable.deletingLastPathComponent().path, token: "")
        return await GitService.runTool([executable.path] + arguments + ["--standalone"], environment: environment,
                                        in: work.path, timeout: 15)
    }

    /// Whether OpenCode here has a login (`opencode auth list`): a mind
    /// only on the user's own. Kept for ten minutes once it says yes.
    static func isSignedIn(executable: URL, own: [String: String], agent: [String: String]?) async -> Bool {
        let key = executable.resolvingSymlinksInPath().path
        if let at = signedIn[key], Date().timeIntervalSince(at) < 600 { return true }
        guard let result = await run(["auth", "list", "--format", "json"], executable: executable, own: own, agent: agent),
              VoiceMindLaunch.openCodeSignedIn(authList: result.stdout) else {
            VoiceAudio.log.notice("mind: opencode is here but not signed in")
            return false
        }
        signedIn[key] = Date()
        return true
    }

    private static var signedIn: [String: Date] = [:]

    /// OpenCode's models, as a call's would list them. Empty when it
    /// couldn't say.
    static func models(executable: URL, own: [String: String]) async -> [VoiceMindModel] {
        guard let result = await run(["models"], executable: executable, own: own, agent: nil) else { return [] }
        return VoiceMindModels.opencode(fromList: result.stdout)
    }
}

private extension String {
    func trimmingSuffix(_ suffix: String) -> String {
        hasSuffix(suffix) ? String(dropLast(suffix.count)) : self
    }
}

// MARK: Gemini CLI

/// `gemini --acp` (`VoiceMindLaunch.gemini`): the Agent Client Protocol,
/// JSON-RPC over stdio. One session (`session/new`, with the tool server as
/// its one MCP server and its token in that request), a `session/prompt`
/// per turn, `session/cancel` to stop one, and the reply read from
/// `session/update` notifications (`GeminiACPParser`).
///
/// Its home is the call's own (`GEMINI_CLI_HOME`, `VoiceMindEnvironment.
/// gemini`): the settings of `VoiceMindLaunch.geminiSettings` and, for a
/// user signed in with Google, a link to their `oauth_creds.json` (a
/// refreshed token is written beside the link, never into their file).
/// What it saves of the conversation is in that home, and goes with the
/// call. Nothing of the user's `~/.gemini` is written, and nothing but its
/// settings' sign-in and model and that one file is read. How it signs in
/// is the user's: the key in their shell's environment, or their Google
/// login, never asked of Gemini CLI itself (its `authenticate` request
/// deletes the login when its method isn't the saved one).
///
/// Asked to stop, it is asked again if the turn is still running after a
/// second, as Pi's and OpenCode's are when a stop reaches them too early.
@available(macOS 26.0, *)
@MainActor
final class GeminiMind: VoiceMind {
    var onEvent: ((VoiceMindEvent) -> Void)?
    var onExit: ((Int32) -> Void)?
    private let process = VoiceMindProcess(label: "gemini")
    private var parser = GeminiACPParser()
    private var queue = VoiceMindQueue()
    private var nextId = 0
    private var waiting: [Int: CheckedContinuation<[String: Any], Error>] = [:]
    private var session: String?

    var isAlive: Bool { process.isAlive }

    /// How long Gemini CLI may take to answer a request while the call
    /// starts (it took 2 to 4 s to answer `session/new`, 2026-12-14).
    nonisolated(unsafe) static var startLimit: TimeInterval = 30

    func start(_ setup: VoiceMindSetup) async throws {
        try await open(setup, mcp: true)
        let made = try await request("session/new", VoiceMindLaunch.geminiSession(folder: setup.work.path, url: setup.url, token: setup.token))
        guard let id = made["sessionId"] as? String else {
            throw VoiceCallError("Gemini CLI didn\u{2019}t start the call\u{2019}s conversation.")
        }
        session = id
        parser.session = id
    }

    /// The process, its own home, and the handshake (`initialize`).
    private func open(_ setup: VoiceMindSetup, mcp: Bool) async throws {
        process.onObject = { [weak self] object in self?.received(object) }
        process.onExit = { [weak self] status in
            guard let self else { return }
            failWaiting("Gemini CLI stopped.")
            onExit?(status)
        }
        let agent = setup.agentIsThis ? setup.agent : nil
        let shell = await VoiceMinds.shellEnvironment(agent, own: setup.own, name: "Gemini CLI")
        let user = VoiceMindEnvironment.userGeminiFolder(shell: shell, own: setup.own, home: FileManager.default.homeDirectoryForCurrentUser)
        let userSettings = VoiceMindEnvironment.readSettings(user.appendingPathComponent(VoiceMindLaunch.geminiSettingsName))
        let envFile = user.appendingPathComponent(Self.envFile)
        let seen = Self.environment(shell, withEnvFileAt: envFile)
        let authType = VoiceMindLaunch.geminiAuthType(settings: userSettings, environment: seen)
        let home = setup.folder.appendingPathComponent("gemini-home")
        let config = home.appendingPathComponent(".gemini")
        try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let prompt = setup.folder.appendingPathComponent(VoiceMindLaunch.geminiPromptName)
        try VoiceMindLaunch.writePrivate(Data(setup.system.utf8), to: prompt)
        try VoiceMindLaunch.writePrivate(
            VoiceMindLaunch.geminiSettings(user: userSettings, tools: mcp ? setup.tools : [], authType: authType),
            to: config.appendingPathComponent(VoiceMindLaunch.geminiSettingsName))
        let login = user.appendingPathComponent(Self.loginFile)
        if authType == "oauth-personal", FileManager.default.fileExists(atPath: login.path) {
            try FileManager.default.createSymbolicLink(at: config.appendingPathComponent(Self.loginFile), withDestinationURL: login)
        }
        // A key kept in `~/.gemini/.env` is read by Gemini CLI from its own
        // home, so the file is linked in the way the sign-in file is.
        if FileManager.default.fileExists(atPath: envFile.path) {
            try FileManager.default.createSymbolicLink(at: config.appendingPathComponent(Self.envFile), withDestinationURL: envFile)
        }
        let environment = VoiceMindEnvironment.gemini(own: setup.own, shell: shell, home: home.path, system: prompt.path,
                                                      folder: setup.executable.deletingLastPathComponent().path)
        try process.run(setup.executable, arguments: VoiceMindLaunch.gemini(model: setup.model),
                        environment: environment, in: setup.work)
        _ = try await request("initialize", VoiceMindLaunch.geminiInitialize)
    }

    /// Gemini CLI's own name for the Google login it keeps, and for the file
    /// its environment may be set in.
    private static let loginFile = "oauth_creds.json"
    private static let envFile = ".env"

    /// The shell's environment with what the user's `.env` file adds of
    /// routing, for seeing how they sign in (never given to the process).
    private static func environment(_ shell: [String: String], withEnvFileAt url: URL) -> [String: String] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return shell }
        return VoiceMindEnvironment.geminiEnvFile(text, over: shell)
    }

    /// Whether a call could sign in as Gemini CLI does for the user: a key
    /// (or a cloud project) in their shell's environment, or their Google
    /// login (`VoiceMindLaunch.geminiSignedIn`).
    static func isSignedIn(own: [String: String], agent: [String: String]?) async -> Bool {
        let shell = await VoiceMinds.shellEnvironment(agent, own: own, name: "Gemini CLI")
        let user = VoiceMindEnvironment.userGeminiFolder(shell: shell, own: own, home: FileManager.default.homeDirectoryForCurrentUser)
        let settings = VoiceMindEnvironment.readSettings(user.appendingPathComponent(VoiceMindLaunch.geminiSettingsName))
        let seen = environment(shell, withEnvFileAt: user.appendingPathComponent(envFile))
        let signedIn = VoiceMindLaunch.geminiSignedIn(
            authType: VoiceMindLaunch.geminiAuthType(settings: settings, environment: seen), environment: seen,
            hasCredentials: FileManager.default.fileExists(atPath: user.appendingPathComponent(loginFile).path))
        if !signedIn { VoiceAudio.log.notice("mind: gemini is here but not signed in") }
        return signedIn
    }

    func send(_ text: String) {
        if let now = queue.send(text) { prompt(now) }
    }

    func interrupt() {
        guard queue.interrupt(), let session, let running = parser.prompt else { return }
        queue.stopWanted = false
        cancel(session: session, prompt: running, attempt: 0)
    }

    func stop() {
        failWaiting("The call ended.")
        process.end()
    }

    private func prompt(_ text: String) {
        guard let session else {
            onEvent?(.turnDone(error: "Gemini CLI isn\u{2019}t ready. End the call and start it again.", cache: nil))
            if let next = queue.finished() { prompt(next) }
            return
        }
        nextId += 1
        parser.promptSent(id: nextId)
        process.write(["jsonrpc": "2.0", "id": nextId, "method": "session/prompt",
                       "params": VoiceMindLaunch.geminiPrompt(session: session, text: text)])
    }

    /// `session/cancel`, a notification. A stop that arrives before the
    /// prompt's run has begun could be lost, so a turn still running a
    /// second later, and still the same, is asked to stop again, up to
    /// four times. (Measured 2026-12-14: a stop ended the turn within 20 ms.)
    private func cancel(session: String, prompt id: Int, attempt: Int) {
        process.write(["jsonrpc": "2.0", "method": "session/cancel", "params": ["sessionId": session]])
        guard attempt < 4 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.parser.prompt == id else { return }
                VoiceAudio.log.notice("mind: gemini still running after a stop (try \(attempt + 2, privacy: .public))")
                self.cancel(session: session, prompt: id, attempt: attempt + 1)
            }
        }
    }

    private func request(_ method: String, _ params: [String: Any]) async throws -> [String: Any] {
        nextId += 1
        let id = nextId
        process.write(["jsonrpc": "2.0", "id": id, "method": method, "params": params])
        return try await withCheckedThrowingContinuation { continuation in
            waiting[id] = continuation
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.startLimit) { [weak self] in
                MainActor.assumeIsolated {
                    self?.waiting.removeValue(forKey: id)?.resume(throwing: VoiceCallError("Gemini CLI didn\u{2019}t answer in time."))
                }
            }
        }
    }

    private func failWaiting(_ message: String) {
        let all = waiting
        waiting = [:]
        for continuation in all.values { continuation.resume(throwing: VoiceCallError(message)) }
    }

    private func received(_ object: [String: Any]) {
        if let method = object["method"] as? String {
            // Gemini CLI asks something of the client: nothing is allowed
            // and nothing is read for it (the call's tools are its MCP
            // server's), and a request left unanswered would hold the turn.
            if let id = object["id"] {
                if method == "session/request_permission" {
                    process.write(["jsonrpc": "2.0", "id": id, "result": ["outcome": ["outcome": "cancelled"]]])
                } else {
                    process.write(["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Not supported."]])
                }
                return
            }
        } else if let id = object["id"] as? Int, let continuation = waiting.removeValue(forKey: id) {
            if let error = object["error"] as? [String: Any] {
                let text = (error["message"] as? String).flatMap { $0.isEmpty ? nil : String($0.prefix(200)) } ?? "no reason given"
                continuation.resume(throwing: VoiceCallError("Gemini CLI couldn\u{2019}t start the call: \(text)"))
            } else {
                continuation.resume(returning: object["result"] as? [String: Any] ?? [:])
            }
            return
        }
        for event in parser.parse(object) {
            onEvent?(event)
            if case .turnDone = event, let next = queue.finished() { prompt(next) }
        }
    }

    /// Gemini CLI's models, from a short-lived process on a home made as a
    /// call's is: those `session/new` says it offers (`availableModels`),
    /// `auto` among them. Empty when it couldn't say.
    static func models(executable: URL, own: [String: String]) async -> [VoiceMindModel] {
        let folder = VoiceCallFolders.new("wortel-voice-models-")
        defer { VoiceCallFolders.removeOnceEnded(folder) }
        let mind = GeminiMind()
        do {
            try FileManager.default.createDirectory(at: folder.appendingPathComponent("work"), withIntermediateDirectories: true)
            try await mind.open(VoiceMindSetup(executable: executable, system: "", url: "http://127.0.0.1:9/mcp", token: "",
                                               mcpConfig: "", tools: [], model: nil, folder: folder, own: own, agent: nil,
                                               agentIsThis: false), mcp: false)
            let made = try await mind.request("session/new", VoiceMindLaunch.geminiSession(
                folder: folder.appendingPathComponent("work").path, url: "", token: nil))
            mind.stop()
            let list = (made["models"] as? [String: Any])?["availableModels"] as? [[String: Any]] ?? []
            return VoiceMindModels.gemini(fromAvailable: list)
        } catch {
            mind.stop()
            VoiceAudio.log.notice("mind: Gemini CLI's models couldn't be read: \(error.localizedDescription, privacy: .private)")
            return []
        }
    }
}

// MARK: Which, where, and with what

/// What a call looks for its engine with: the session's agent (its
/// command, as `Session.runningAgent` names it), the file its process runs
/// (`VoiceCall.agentCommand`), its environment, and the session's folders
/// and repositories, where no engine is ever taken from.
struct VoiceMindSearch {
    var agent: String?
    /// The agent chosen in Settings, nil for "Same as the session".
    var chosen: VoiceMindEngine?
    var agentCommand: URL?
    var agentEnvironment: [String: String]?
    var excluded: [String] = []
    var own = ProcessInfo.processInfo.environment
}

/// Which engines can be a mind on this Mac, where each is, and the models
/// each offers: found off main, kept for the app's run.
@available(macOS 26.0, *)
@MainActor
enum VoiceMinds {
    /// The engine a call thinks with, its command, and why it isn't the
    /// session's own agent when that couldn't be used
    /// (`VoiceMindEngine.pick`): the one chosen in Settings when it can be a
    /// mind, and no other; with none chosen, the session's own agent when
    /// it can, else Claude Code, Pi, Codex, OpenCode, Gemini CLI, the
    /// first that can. The words to say when it can't start: what stands
    /// in the way (`VoiceMindProblem`: not found, too old, no version, not
    /// signed in), and what to do.
    ///
    /// The session's agent's command is the file its process runs
    /// (`search.agentCommand`); any other is looked for only where a
    /// project can't put one (`locate`). Until the security review of
    /// 1d8df1b2 the session agent's `PATH` came first, so a project could
    /// have a `pi` of its own run with the user's login.
    ///
    /// Pi is the exception to "the session agent's file first": the login
    /// shell's `pi` comes before it (`VoiceMindEngine.commandSources`).
    static func choose(_ search: VoiceMindSearch) async
        -> Result<(engine: VoiceMindEngine, url: URL, because: String?), VoiceCallError> {
        let own = search.own
        let first = search.agent.flatMap(VoiceMindEngine.init(rawValue:))
        var found: [VoiceMindEngine: URL] = [:]
        var met: [VoiceMindEngine: VoiceMindProblem] = [:]
        // The one chosen, alone: a call never thinks with another
        // (2026-12-15). With none, the rule of "Same as the session": the
        // session's agent, then the fixed order.
        var candidates: [VoiceMindEngine] = []
        let order = search.chosen.map { [$0] } ?? ([first].compactMap { $0 } + VoiceMindEngine.order)
        for engine in order where !candidates.contains(engine) {
            candidates.append(engine)
        }
        for engine in candidates {
            let isAgents = engine == first
            var url: URL?
            var problem = VoiceMindProblem.notFound
            for source in engine.commandSources(isSessionAgent: isAgents) where url == nil {
                let looked: Result<URL, VoiceMindProblem>
                switch source {
                case .loginShell: looked = await lookUpInShell(engine, excluding: search.excluded)
                case .sessionAgent:
                    guard let command = search.agentCommand else { continue }
                    looked = await lookUp(engine, at: command)
                case .places: looked = await lookUp(engine, excluding: search.excluded, shellFirst: false)
                }
                switch looked {
                case .success(let at): url = at
                case .failure(let why): problem = problem.then(why)
                }
            }
            guard let url else {
                met[engine] = problem
                continue
            }
            if let signIn = await signInProblem(engine, url, own: own, agent: isAgents ? search.agentEnvironment : nil) {
                met[engine] = signIn
                continue
            }
            found[engine] = url
            break
        }
        for (engine, problem) in met { problems[engine] = problem }
        for engine in found.keys { problems[engine] = nil }
        switch VoiceMindEngine.pick(agent: search.agent, chosen: search.chosen, canRun: { found[$0] != nil }, problems: met) {
        case .think(let engine, let because):
            guard let url = found[engine] else { return .failure(VoiceCallError(VoiceMindEngine.noneMessage)) }
            if let because {
                VoiceAudio.log.notice("mind: thinking with \(engine.command, privacy: .public), as the session's agent couldn't be used (\(because, privacy: .public))")
            }
            return .success((engine, url, because))
        case .refuse(let message):
            VoiceAudio.log.notice("mind: no call (\(message, privacy: .public))")
            return .failure(VoiceCallError(message))
        }
    }

    /// Why each engine couldn't think for a call when it was last looked
    /// for, by a call or by Settings, for the app's run; gone once it can.
    /// Settings' Agent row says the chosen one's (`VoiceMindModels.agentNote`).
    private(set) static var problems: [VoiceMindEngine: VoiceMindProblem] = [:]

    /// Why `engine`, found at `url`, can't sign in for a call, or nil when
    /// it can: Codex whose login can't be used, OpenCode or Gemini CLI not
    /// signed in. `agent`: the session's environment, when it runs this
    /// engine.
    private static func signInProblem(_ engine: VoiceMindEngine, _ url: URL, own: [String: String],
                                      agent: [String: String]?) async -> VoiceMindProblem? {
        switch engine {
        case .codex:
            guard let problem = CodexMind.signInProblem(own: own, agent: agent) else { return nil }
            VoiceAudio.log.notice("mind: codex is here but can't sign in for a call (\(problem, privacy: .public))")
            return .notSignedIn(problem)
        case .opencode:
            guard await !OpenCodeMind.isSignedIn(executable: url, own: own, agent: agent) else { return nil }
            return .notSignedIn(VoiceMindLaunch.openCodeSignedOutMessage)
        case .gemini:
            guard await !GeminiMind.isSignedIn(own: own, agent: agent) else { return nil }
            return .notSignedIn(VoiceMindLaunch.geminiSignedOutMessage)
        case .claude, .pi:
            return nil
        }
    }

    /// Every engine that can be a mind here, with its command, as a call
    /// from no session would find it. Why each other one can't is kept
    /// (`problems`).
    static func available() async -> [VoiceMindEngine: URL] {
        var found: [VoiceMindEngine: URL] = [:]
        let own = ProcessInfo.processInfo.environment
        for engine in VoiceMindEngine.order {
            switch await lookUp(engine, excluding: []) {
            case .failure(let problem):
                problems[engine] = problem
            case .success(let url):
                if let problem = await signInProblem(engine, url, own: own, agent: nil) {
                    problems[engine] = problem
                    continue
                }
                problems[engine] = nil
                found[engine] = url
            }
        }
        return found
    }

    static func make(_ engine: VoiceMindEngine) -> VoiceMind {
        switch engine {
        case .claude: ClaudeMind()
        case .pi: PiMind()
        case .codex: CodexMind()
        case .opencode: OpenCodeMind()
        case .gemini: GeminiMind()
        }
    }

    /// `engine`'s command found where a call may take one from (`locate`),
    /// when it is new enough (`versionProblem`), or why there is none: the
    /// first problem met in that order that is more than "not found"
    /// (`VoiceMindProblem.then`).
    /// Every place is tried in order until one is new enough, so an old
    /// `codex` on PATH or a half-written release folder doesn't hide the
    /// Codex app's good copy (review of 1d8df1b2..6b23b5fc).
    ///
    /// For an engine that prefers the login shell's, that one is tried
    /// first (`shellFirst`, off for a caller that has tried it already).
    static func lookUp(_ engine: VoiceMindEngine, excluding excluded: [String],
                       shellFirst: Bool = true) async -> Result<URL, VoiceMindProblem> {
        var problem = VoiceMindProblem.notFound
        if shellFirst, engine.prefersLoginShell {
            switch await lookUpInShell(engine, excluding: excluded) {
            case .success(let url): return .success(url)
            case .failure(let why): problem = problem.then(why)
            }
        }
        for url in await locate(engine.command, excluding: excluded) {
            guard let why = await versionProblem(engine, url) else { return .success(url) }
            problem = problem.then(why)
        }
        return .failure(problem)
    }

    /// What the login shell runs as `engine`'s command, when a call may
    /// take it (`VoiceMindEngine.isTrusted`) and it is new enough.
    static func lookUpInShell(_ engine: VoiceMindEngine, excluding excluded: [String]) async -> Result<URL, VoiceMindProblem> {
        guard let url = await shellCommand(engine.command, excluding: excluded) else { return .failure(.notFound) }
        if let why = await versionProblem(engine, url) { return .failure(why) }
        return .success(url)
    }

    /// `url`, the command the session's agent runs, when it can still be
    /// run and is new enough.
    static func runnable(_ engine: VoiceMindEngine, at url: URL) async -> URL? {
        try? await lookUp(engine, at: url).get()
    }

    static func lookUp(_ engine: VoiceMindEngine, at url: URL) async -> Result<URL, VoiceMindProblem> {
        guard FileManager.default.isExecutableFile(atPath: url.path) else { return .failure(.notFound) }
        if let why = await versionProblem(engine, url) { return .failure(why) }
        return .success(url)
    }

    /// Nil when the command at `url` is at least `engine.minimumVersion`;
    /// else why not: too old, or no version read.
    /// Asked of it once per file (its links followed, and when it last
    /// changed); a version too old, or none read, is asked again next time,
    /// so an update in place is seen (review of 1d8df1b2).
    private static func versionProblem(_ engine: VoiceMindEngine, _ url: URL) async -> VoiceMindProblem? {
        guard let minimum = engine.minimumVersion else { return nil }
        let file = url.resolvingSymlinksInPath()
        let changed = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let key = "\(file.path)|\(changed?.timeIntervalSince1970 ?? 0)"
        if newEnough.contains(key) { return nil }
        let shell = engine.prefersLoginShell ? await loginShellEnvironment() : nil
        let env = VoiceMindEnvironment.version(shell: shell, own: ProcessInfo.processInfo.environment,
                                               folder: url.deletingLastPathComponent().path, engine: engine)
        let result = await GitService.runTool([url.path, "--version"], environment: env,
                                              in: NSTemporaryDirectory(), timeout: 10)
        // Only a command that succeeded says its version: an error can
        // hold a dotted number of its own (an address, a runtime's
        // minimum) that would pass for one.
        let version = result.status == 0 ? VoiceMindEngine.version(in: result.stdout + "\n" + result.stderr) : nil
        guard let version else {
            VoiceAudio.log.notice("mind: \(engine.command, privacy: .public) is here but said no version (status \(result.status, privacy: .public))")
            return .versionUnreadable
        }
        guard VoiceMindEngine.isNewEnough(version, minimum: minimum) else {
            VoiceAudio.log.notice("mind: \(engine.command, privacy: .public) is here but too old to be a mind (version \(version.map(String.init).joined(separator: "."), privacy: .public))")
            return .tooOld(version: version, minimum: minimum)
        }
        newEnough.insert(key)
        return nil
    }

    private static var newEnough: Set<String> = []

    /// A command: on Wortel's own `PATH`, in the folders installers use,
    /// and last as the login shell finds it (nvm, fnm, mise and the like
    /// put agents where only the shell's files say), asked once and kept.
    /// Only absolute folders, never a `node_modules` one, and nothing in
    /// the session's folders or repositories (`excluded`,
    /// `VoiceMindEngine.searchPlaces`).
    /// Where the Codex app keeps a `codex` it doesn't put on PATH, so
    /// someone with only the app still has a mind: the copy it updates
    /// itself (`~/.codex/packages/app-server-daemon/releases/<version>-<arch>/bin`,
    /// newest first), then the one in its bundle, which lags (0.171 in the
    /// bundle beside 0.177.4 there, checked 2026-12-14). Searched last,
    /// after any `codex` of the person's own.
    static func codexAppPlaces(home: String) -> [String] {
        let releases = "\(home)/.codex/packages/app-server-daemon/releases"
        let versions = ((try? FileManager.default.contentsOfDirectory(atPath: releases)) ?? [])
            .filter { !$0.hasPrefix(".") }
            .sorted { lhs, rhs in
                let parts = { (name: String) in
                    (name.split(separator: "-").first ?? "").split(separator: ".").map { Int($0) ?? 0 }
                }
                return parts(lhs).lexicographicallyPrecedes(parts(rhs)) == false && parts(lhs) != parts(rhs)
            }
        return versions.map { "\(releases)/\($0)/bin" } + [
            "/Applications/Codex.app/Contents/Resources/codex-cli/bin",
            "\(home)/Applications/Codex.app/Contents/Resources/codex-cli/bin",
        ]
    }

    static func locate(_ command: String, excluding excluded: [String]) async -> [URL] {
        let home = NSHomeDirectory()
        let fixed = GitService.installDirectories + [
            "\(home)/.claude/local", "\(home)/.bun/bin", "\(home)/.npm-global/bin", "\(home)/.volta/bin",
            "\(home)/.local/share/fnm/aliases/default/bin",
        ] + codexAppPlaces(home: home)
        var found: [URL] = []
        for place in VoiceMindEngine.searchPlaces(path: ProcessInfo.processInfo.environment["PATH"], fixed: fixed,
                                                  excluding: excluded) {
            let candidate = URL(fileURLWithPath: place).appendingPathComponent(command)
            if FileManager.default.isExecutableFile(atPath: candidate.path) { found.append(candidate) }
        }
        if let shell = await shellCommand(command, excluding: excluded) { found.append(shell) }
        // One file reached by two places (a link and its target) is asked once.
        var seen = Set<String>()
        return found.filter { seen.insert($0.resolvingSymlinksInPath().path).inserted }
    }

    /// `command` as the login shell runs it (`command -v`), when a call may
    /// take it. The shell is asked once, for every engine's command, and
    /// again when what it said has gone (fnm's folders are a shell's own,
    /// and are cleaned up). A shell that gave no whole answer (too slow, cut
    /// off before its end marker) is not remembered: it is asked again, at
    /// most every 30 seconds, so one slow start doesn't hide a command for
    /// the rest of the app's run.
    static func shellCommand(_ command: String, excluding excluded: [String]) async -> URL? {
        let stale = shellPaths == nil || shellPaths?[command].map({ !FileManager.default.isExecutableFile(atPath: $0) }) == true
        if stale, shellFailedAt.map({ Date().timeIntervalSince($0) > 30 }) ?? true {
            if let answer = await askShell() {
                shellPaths = answer
                shellFailedAt = nil
            } else {
                shellFailedAt = Date()
                VoiceAudio.log.notice("mind: the login shell gave no whole answer for the agents' commands")
            }
        }
        guard let shell = shellPaths?[command], VoiceMindEngine.isTrusted(shell, excluding: excluded) else { return nil }
        return URL(fileURLWithPath: shell)
    }

    /// What the login shell says each engine's command is, by name: only
    /// absolute paths (an alias or a function can't be started).
    private static var shellPaths: [String: String]?
    private static var shellFailedAt: Date?

    /// Nil when the shell gave no whole answer, to be asked again.
    private static func askShell() async -> [String: String]? {
        let shell = ShellSpawn.loginShell()
        let names = VoiceMindEngine.order.map(\.command).joined(separator: " ")
        let script: String
        switch ShellSpawn.Shell(path: shell) {
        case .zsh, .bash:
            script = "echo wortel-minds-begin; for c in \(names); do p=$(command -v \"$c\" 2>/dev/null) && echo \"$c=$p\"; done; echo wortel-minds-end"
        case .fish:
            script = "echo wortel-minds-begin; for c in \(names); set p (command -v $c 2>/dev/null); and echo \"$c=$p\"; end; echo wortel-minds-end"
        case .other:
            return [:]
        }
        guard let output = await LoginShell.ask([shell, "-l", "-i", "-c", script]) else { return nil }
        var found: [String: String] = [:]
        var inside = false
        var whole = false
        for line in output.split(whereSeparator: \.isNewline).map(String.init) {
            if line == "wortel-minds-begin" { inside = true; continue }
            if line == "wortel-minds-end" { whole = inside; break }
            guard inside, let equals = line.firstIndex(of: "=") else { continue }
            let value = String(line[line.index(after: equals)...])
            guard value.hasPrefix("/"), FileManager.default.isExecutableFile(atPath: value) else { continue }
            found[String(line[..<equals])] = value
        }
        return whole ? found : nil
    }

    /// The environment an engine the user runs in a terminal has there:
    /// that of the one running in the session (`agent`, given only when it
    /// is this engine), else their login shell's, else, when the shell
    /// didn't answer, Wortel's.
    static func shellEnvironment(_ agent: [String: String]?, own: [String: String], name: String) async -> [String: String] {
        if let agent { return agent }
        if let shell = await loginShellEnvironment() { return shell }
        VoiceAudio.log.notice("mind: the login shell gave no environment, \(name, privacy: .public) gets Wortel's")
        return own
    }

    /// The environment the user's login shell makes (login and
    /// interactive, as a session's shell starts, so `.zprofile` and
    /// `.zshrc` exports are in it), from Wortel's own, as a terminal's
    /// shell starts from it. Asked again after five seconds
    /// (`recentShellEnvironment`), as a key a startup file sets may change
    /// (one fetched by a command, a new export); it took 0.37 s
    /// cold and 0.05 s warm on a Mac with a short `.zshrc` (2026-12-14).
    /// Nil when the shell didn't answer in four seconds, or is one Wortel
    /// can't ask.
    static func loginShellEnvironment() async -> [String: String]? {
        if let recent = recentShellEnvironment, Date().timeIntervalSince(recent.at) < 5 { return recent.environment }
        let shell = ShellSpawn.loginShell()
        guard ShellSpawn.Shell(path: shell) != .other else { return nil }
        guard let output = await LoginShell.ask([shell, "-l", "-i", "-c", VoiceMindEnvironment.shellEnvironmentScript]),
              let environment = VoiceMindEnvironment.shellEnvironment(fromOutput: output)
        else { return nil }
        recentShellEnvironment = (environment, Date())
        return environment
    }

    /// The login shell's last answer, kept five seconds so a version check
    /// and the start right after it (or the model list) ask the shell
    /// once, while a call a minute later sees a changed `.zshrc`. No answer
    /// is never kept.
    private static var recentShellEnvironment: (environment: [String: String], at: Date)?

    /// The model `engine` thinks on when none is chosen, when its own
    /// settings say (the system prompt names it, `VoiceMindModels.
    /// identity`): Claude Code's `ANTHROPIC_MODEL` or settings' `model`,
    /// Pi's `defaultProvider`/`defaultModel`, Codex's `model` (a profile's
    /// first), OpenCode's config's `model`. `agent` is the session agent's
    /// environment, nil unless it runs this engine (Claude Code takes only
    /// its route, as its mind does).
    static func defaultModel(_ engine: VoiceMindEngine, own: [String: String], agent: [String: String]?) -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        switch engine {
        case .claude:
            let files = VoiceMindEnvironment.settingsFiles(environment: own, home: home)
            let routing = VoiceMindEnvironment.make(own: own, agent: VoiceMindEnvironment.agentRouting(agent),
                                                    settings: VoiceMindEnvironment.settingsRouting(files: files))
            if let model = routing["ANTHROPIC_MODEL"], !model.isEmpty { return model }
            return VoiceMindModels.claudeDefault(settings: files.compactMap(VoiceMindEnvironment.readSettings))
        case .pi:
            let folder = VoiceMindEnvironment.userPiAgentDir(own: own, agent: agent, home: home)
            return VoiceMindModels.piDefault(settings: VoiceMindEnvironment.readSettings(folder.appendingPathComponent("settings.json")))
        case .codex:
            let user = VoiceMindEnvironment.userCodexHome(own: own, agent: agent, home: home)
            let config = VoiceMindEnvironment.readSettings(user.appendingPathComponent("config.toml"))
                .map { String(decoding: $0, as: UTF8.self) } ?? ""
            return VoiceMindLaunch.codexRouting(userConfig: config).model
        case .opencode:
            return OpenCodeMind.routing(own: own)["model"] as? String
        case .gemini:
            if let model = (agent?["GEMINI_MODEL"] ?? own["GEMINI_MODEL"]), VoiceMindModels.isModelID(model) { return model }
            let folder = VoiceMindEnvironment.userGeminiFolder(shell: agent, own: own, home: home)
            return VoiceMindModels.geminiDefault(settings: VoiceMindEnvironment.readSettings(
                folder.appendingPathComponent(VoiceMindLaunch.geminiSettingsName)))
        }
    }

    // MARK: Models

    /// Each engine's models as last read (`refreshModels`), for Settings.
    /// Claude Code's are its aliases and need no reading.
    private(set) static var models: [VoiceMindEngine: [VoiceMindModel]] = [:]
    private static var modelsRead: (key: String, at: Date)?

    /// Reads Pi's, Codex's, OpenCode's and Gemini CLI's models again, off main, and the engines that
    /// can run here. Settings asks when its Voice page is shown.
    static func refreshModels() async -> [VoiceMindEngine] {
        let found = await available()
        // Codex's list costs an app-server's start: read again at most
        // every ten minutes, or when a command moved.
        let key = found.map { "\($0.key.rawValue)=\($0.value.path)" }.sorted().joined(separator: ",")
        if let read = modelsRead, read.key == key, Date().timeIntervalSince(read.at) < 600 {
            return VoiceMindEngine.order.filter { found[$0] != nil }
        }
        modelsRead = (key, Date())
        let own = ProcessInfo.processInfo.environment
        for (engine, url) in found {
            switch engine {
            case .claude:
                continue
            case .pi:
                models[.pi] = await piModels(executable: url, own: own)
            case .codex:
                models[.codex] = await CodexMind.models(executable: url, own: own, agent: nil)
            case .opencode:
                models[.opencode] = await OpenCodeMind.models(executable: url, own: own)
            case .gemini:
                models[.gemini] = await GeminiMind.models(executable: url, own: own)
            }
        }
        return VoiceMindEngine.order.filter { found[$0] != nil }
    }

    /// Pi's models as a call's Pi would list them: on an agent folder made
    /// as a call's is, in the environment a call from no session gets
    /// (`PiMind.shellEnvironment`), with the call's flags
    /// (`VoiceMindLaunch.piListModels`), so a provider a package of the
    /// user's adds is in the menu, as a call reaches it.
    private static func piModels(executable: URL, own: [String: String]) async -> [VoiceMindModel] {
        let folder = VoiceCallFolders.new("wortel-voice-models-")
        defer { VoiceCallFolders.removeOnceEnded(folder) }
        let agentDir = folder.appendingPathComponent("pi-agent")
        let shell = await PiMind.shellEnvironment(nil, own: own)
        do {
            try VoiceMindLaunch.makePiAgentDir(agentDir, user: VoiceMindEnvironment.userPiAgentDir(
                own: own, agent: shell, home: FileManager.default.homeDirectoryForCurrentUser))
        } catch {
            VoiceAudio.log.notice("mind: Pi's models couldn't be read: \(error.localizedDescription, privacy: .private)")
            return []
        }
        let env = VoiceMindEnvironment.pi(shell: shell, agentDir: agentDir.path,
                                          folder: executable.deletingLastPathComponent().path, url: "", token: "")
        let result = await GitService.runTool([executable.path] + VoiceMindLaunch.piListModels(agentDir: agentDir.path),
                                              environment: env, in: folder.path, timeout: 15)
        return VoiceMindModels.pi(fromList: result.stdout)
    }
}
