import Foundation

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

    var isAlive: Bool { process?.isRunning == true && input != nil }

    func run(_ executable: URL, arguments: [String], environment: [String: String], in folder: URL) throws {
        let process = Process()
        process.executableURL = executable
        process.currentDirectoryURL = folder
        process.arguments = arguments
        process.environment = environment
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
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.exited(status: status) }
            }
        }
        try process.run()
        self.process = process
        input = stdin.fileHandleForWriting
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

    /// Closing stdin ends each engine; a moment later, it is made to.
    func end() {
        ending = true
        try? input?.close()
        input = nil
        let process = self.process
        self.process = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            if process?.isRunning == true { process?.terminate() }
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
        let arguments = VoiceMindLaunch.claude(system: setup.system, mcpConfig: setup.mcpConfig,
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
@available(macOS 26.0, *)
@MainActor
final class PiMind: VoiceMind {
    var onEvent: ((VoiceMindEvent) -> Void)?
    var onExit: ((Int32) -> Void)?
    private let process = VoiceMindProcess(label: "pi")
    private var parser = PiRPCParser()
    private var queue = VoiceMindQueue()

    var isAlive: Bool { process.isAlive }

    func start(_ setup: VoiceMindSetup) async throws {
        process.onObject = { [weak self] object in self?.received(object) }
        process.onExit = { [weak self] status in self?.onExit?(status) }
        let extensionFile = setup.folder.appendingPathComponent("wortel-voice.ts")
        try VoiceMindLaunch.piExtension.write(to: extensionFile, atomically: true, encoding: .utf8)
        let environment = VoiceMindEnvironment.pi(own: setup.own, agent: setup.agentIsThis ? setup.agent : nil,
                                                  folder: setup.executable.deletingLastPathComponent().path,
                                                  url: setup.url, token: setup.token)
        let arguments = VoiceMindLaunch.pi(system: setup.system, extensionPath: extensionFile.path, model: setup.model)
        try process.run(setup.executable, arguments: arguments, environment: environment, in: setup.work)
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

    func stop() { process.end() }

    /// The running prompt's run has started.
    private var runStarted = false

    private func abort() {
        queue.stopWanted = false
        process.write(["type": "abort"])
    }

    private func prompt(_ text: String) {
        runStarted = false
        process.write(["type": "prompt", "message": text])
    }

    private func received(_ object: [String: Any]) {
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
/// (`VoiceMindLaunch.codexRouting`). Measured 2026-12-14 with Codex 0.174.0:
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
        let variables = try Self.makeHome(home, own: own, agent: agent)
        let environment = VoiceMindEnvironment.codex(own: own, agent: agent, variables: variables, home: home.path,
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

    /// The call's `CODEX_HOME`: the user's `auth.json` linked in, and a
    /// `config.toml` of their routing alone. Returns the variables that
    /// routing reads its keys from.
    static func makeHome(_ home: URL, own: [String: String], agent: [String: String]?) throws -> [String] {
        let manager = FileManager.default
        try manager.createDirectory(at: home, withIntermediateDirectories: true)
        let user = VoiceMindEnvironment.userCodexHome(own: own, agent: agent, home: manager.homeDirectoryForCurrentUser)
        let auth = user.appendingPathComponent("auth.json")
        if manager.fileExists(atPath: auth.path) {
            try manager.createSymbolicLink(at: home.appendingPathComponent("auth.json"), withDestinationURL: auth)
        }
        let config = VoiceMindEnvironment.readSettings(user.appendingPathComponent("config.toml"))
            .map { String(decoding: $0, as: UTF8.self) } ?? ""
        let routing = VoiceMindLaunch.codexRouting(userConfig: config)
        try routing.config.write(to: home.appendingPathComponent("config.toml"), atomically: true, encoding: .utf8)
        return routing.variables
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
            onEvent?(.turnDone(error: "Codex isn\u{2019}t ready.", cache: nil))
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
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("wortel-voice-models-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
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

// MARK: Which, where, and with what

/// Which engines can be a mind on this Mac, where each is, and the models
/// each offers: found off main, kept for the app's run.
@available(macOS 26.0, *)
@MainActor
enum VoiceMinds {
    /// The engine a call on a session running `agent` thinks with, and its
    /// command (`VoiceMindEngine.choose`): the session's own agent when it
    /// can be a mind, else Claude Code, Pi, Codex, the first that can. Nil
    /// when none can. `environment` is the session agent's, whose `PATH`
    /// is the user's shell's.
    static func choose(agent: String?, environment: [String: String]?) async -> (VoiceMindEngine, URL)? {
        var found: [VoiceMindEngine: URL] = [:]
        let first = agent.flatMap(VoiceMindEngine.init(rawValue:))
        for engine in ([first].compactMap { $0 } + VoiceMindEngine.order) where found[engine] == nil {
            if let url = await runnable(engine, environment: environment) {
                found[engine] = url
                break
            }
        }
        guard let engine = VoiceMindEngine.choose(agent: agent, canRun: { found[$0] != nil }),
              let url = found[engine] else { return nil }
        return (engine, url)
    }

    /// Every engine that can be a mind here, with its command.
    static func available(environment: [String: String]? = nil) async -> [VoiceMindEngine: URL] {
        var found: [VoiceMindEngine: URL] = [:]
        for engine in VoiceMindEngine.order {
            if let url = await runnable(engine, environment: environment) { found[engine] = url }
        }
        return found
    }

    static func make(_ engine: VoiceMindEngine) -> VoiceMind {
        switch engine {
        case .claude: ClaudeMind()
        case .pi: PiMind()
        case .codex: CodexMind()
        }
    }

    /// `engine`'s command, when it is here and new enough
    /// (`VoiceMindEngine.minimumVersion`). The version is asked of it
    /// once per file (its path and when it last changed).
    static func runnable(_ engine: VoiceMindEngine, environment: [String: String]?) async -> URL? {
        guard let url = await locate(engine.command, environment: environment) else { return nil }
        guard let minimum = engine.minimumVersion else { return url }
        let changed = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let key = "\(url.path)|\(changed?.timeIntervalSince1970 ?? 0)"
        let version: [Int]?
        if let known = versions[key] {
            version = known
        } else {
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = url.deletingLastPathComponent().path + ":" + (env["PATH"] ?? "/usr/bin:/bin")
            let result = await GitService.runTool([url.path, "--version"], environment: env,
                                                  in: NSTemporaryDirectory(), timeout: 10)
            version = VoiceMindEngine.version(in: result.stdout + "\n" + result.stderr)
            if version != nil { versions[key] = version }
        }
        guard let version, VoiceMindEngine.isNewEnough(version, minimum: minimum) else {
            VoiceAudio.log.notice("mind: \(engine.command, privacy: .public) is here but can't be a mind (version \(version?.map(String.init).joined(separator: ".") ?? "unknown", privacy: .public))")
            return nil
        }
        return url
    }

    private static var versions: [String: [Int]] = [:]

    /// A command: on the session agent's `PATH` (the user's shell's), on
    /// Wortel's, in the folders installers use, and last as the login
    /// shell finds it (nvm, fnm, mise and the like put agents where only
    /// the shell's files say), asked once and kept.
    static func locate(_ command: String, environment: [String: String]?) async -> URL? {
        let home = NSHomeDirectory()
        let path = { (env: [String: String]?) in env?["PATH"]?.split(separator: ":").map(String.init) ?? [] }
        let places = path(environment) + path(ProcessInfo.processInfo.environment) + GitService.installDirectories + [
            "\(home)/.claude/local", "\(home)/.bun/bin", "\(home)/.npm-global/bin", "\(home)/.volta/bin",
            "\(home)/.local/share/fnm/aliases/default/bin",
        ]
        for place in places {
            let candidate = URL(fileURLWithPath: place).appendingPathComponent(command)
            if FileManager.default.isExecutableFile(atPath: candidate.path) { return candidate }
        }
        if shellPaths == nil { shellPaths = await askShell() }
        return shellPaths?[command].map(URL.init(fileURLWithPath:))
    }

    /// What the login shell says each engine's command is, by name: only
    /// absolute paths (an alias or a function can't be started).
    private static var shellPaths: [String: String]?

    private static func askShell() async -> [String: String] {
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
        let result = await GitService.runTool([shell, "-l", "-i", "-c", script], environment: ProcessInfo.processInfo.environment,
                                              in: NSHomeDirectory(), timeout: 4)
        var found: [String: String] = [:]
        var inside = false
        for line in result.stdout.split(whereSeparator: \.isNewline).map(String.init) {
            if line == "wortel-minds-begin" { inside = true; continue }
            if line == "wortel-minds-end" { break }
            guard inside, let equals = line.firstIndex(of: "=") else { continue }
            let value = String(line[line.index(after: equals)...])
            guard value.hasPrefix("/"), FileManager.default.isExecutableFile(atPath: value) else { continue }
            found[String(line[..<equals])] = value
        }
        return found
    }

    // MARK: Models

    /// Each engine's models as last read (`refreshModels`), for Settings.
    /// Claude Code's are its aliases and need no reading.
    private(set) static var models: [VoiceMindEngine: [VoiceMindModel]] = [:]
    private static var modelsRead: (key: String, at: Date)?

    /// Reads Pi's and Codex's models again, off main, and the engines that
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
        for (engine, url) in found {
            switch engine {
            case .claude:
                continue
            case .pi:
                var env = VoiceMindEnvironment.base(own: ProcessInfo.processInfo.environment)
                env["PATH"] = url.deletingLastPathComponent().path + ":" + (env["PATH"] ?? "/usr/bin:/bin")
                env["PI_OFFLINE"] = "1"
                let result = await GitService.runTool([url.path, "--offline", "--list-models"], environment: env,
                                                      in: NSTemporaryDirectory(), timeout: 15)
                models[.pi] = VoiceMindModels.pi(fromList: result.stdout)
            case .codex:
                models[.codex] = await CodexMind.models(executable: url, own: ProcessInfo.processInfo.environment, agent: nil)
            }
        }
        return VoiceMindEngine.order.filter { found[$0] != nil }
    }
}
