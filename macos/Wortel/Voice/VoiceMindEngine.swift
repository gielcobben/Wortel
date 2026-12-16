import Foundation

/// The agent a voice call's mind runs on: Claude Code, Pi, Codex, OpenCode or
/// Gemini CLI, each
/// headless, with Wortel's tools and nothing of the user's work set up
/// (`VoiceMind`, `docs/voice-call.md`, "The mind runs on the session's
/// agent"). Foundation only, so `VoiceMindEngineTests` can hold it: which
/// one a call takes, the models Settings offers for each, and the command
/// line and first messages each is started with.
///
/// Asked for 2026-12-14: a call ran on `claude -p` alone, so a Pi user with
/// no Claude Code couldn't call. "It should all default and work the same":
/// one rule for which engine, one rule for the model. The same day, for
/// the same reason, Settings got two rows, Agent and Model, rather than a
/// model for each agent in one menu.
enum VoiceMindEngine: String, CaseIterable, Sendable {
    // The agent's command, as `Session.runningAgent` names it.
    case claude, pi, codex, opencode, gemini

    /// Tried in this order when the session's own agent can't be the mind
    /// (another agent, none, or one not installed here). OpenCode, added
    /// last (2026-12-14), and Gemini CLI after it (the same day), so no one's
    /// call moved.
    static let order: [VoiceMindEngine] = [.claude, .pi, .codex, .opencode, .gemini]

    var name: String {
        switch self {
        case .claude: "Claude Code"
        case .pi: "Pi"
        case .codex: "Codex"
        case .opencode: "OpenCode"
        case .gemini: "Gemini CLI"
        }
    }

    var command: String { rawValue }

    /// Whether the engine's stream says what a tool call's input is. Gemini
    /// CLI's doesn't (its `tool_call` update has a title with the arguments
    /// cut short, no more), so an acting call is matched to the wanted
    /// turn's block by its tool alone (`VoiceBrain.turnOf`).
    var knowsToolInput: Bool { self != .gemini }

    /// The oldest version that can be a mind, nil for any. Pi 1.9.0 is the
    /// oldest tried: a whole call ran on it (every flag, Wortel's extension
    /// first, a tool call through its built-in MCP, an interrupt, `--list-
    /// models`, a question cancelled; 2026-12-14). Before that Wortel held
    /// Pi to 1.10 for its built-in MCP, which 1.9.0's package has too
    /// (`dist/extensions/mcp`); an older Pi was not tried. Codex is held to the version the app-server's protocol was
    /// read from and tried with (0.174.0, 2026-12-14), OpenCode to the V2
    /// whose server (`opencode serve --stdio`) and API were read and tried
    /// (2.4.3, 2026-12-14); the 1.x line has neither. Gemini CLI to the one
    /// whose `--acp` was read and tried (0.73.0, 2026-12-14).
    var minimumVersion: [Int]? {
        switch self {
        case .claude: nil
        case .pi: [1, 9, 0]
        case .codex: [0, 174, 0]
        case .opencode: [2, 4, 3]
        case .gemini: [0, 73, 0]
        }
    }

    /// Whether the `pi` the login shell runs is the one a call takes before
    /// the session's own command and any other place (`VoiceMinds.choose`).
    /// A user's `pi` may be a wrapper earlier on their shell's `PATH` that
    /// sets up their provider and then runs the real Pi; what the session's
    /// Pi runs is then the real one's script, and a call on that, or on a
    /// `pi` Wortel found in a folder installers use, said Pi wasn't logged in.
    /// The wrapper reaches the same Pi. Not the others, which took no such
    /// report and whose mind is made from their own files and the
    /// session's environment (`VoiceMindEnvironment`), so the file the
    /// session runs, the one exact thing known of it, stays first. Gemini
    /// CLI is one of them: its setup is its settings file and the routing in
    /// the user's shell (`VoiceMindEnvironment.gemini`), neither of which
    /// a wrapper in front of `gemini` is needed to read, and no one has
    /// reported such a wrapper.
    var prefersLoginShell: Bool { self == .pi }

    /// Where a call looks for this engine's command, in order: the login
    /// shell's (`prefersLoginShell`), the file the session's agent runs
    /// (when it is this engine), then the places a project can't put one
    /// (`VoiceMinds.locate`).
    enum CommandSource: Equatable { case loginShell, sessionAgent, places }

    func commandSources(isSessionAgent: Bool) -> [CommandSource] {
        (prefersLoginShell ? [.loginShell] : []) + (isSessionAgent ? [.sessionAgent] : []) + [.places]
    }

    /// The rule of "Same as the session": the agent of a session running
    /// `agent` when it can be a mind here, else the first in `order` that
    /// can. Nil when none can: the call doesn't start (`noneMessage`). An
    /// agent chosen in Settings never comes here (`pick`).
    static func choose(agent: String?, canRun: (VoiceMindEngine) -> Bool) -> VoiceMindEngine? {
        if let agent, let own = VoiceMindEngine(rawValue: agent), canRun(own) { return own }
        return order.first(where: canRun)
    }

    /// The engine a call thinks with, or the words that say why it can't
    /// start. The one chosen in Settings (`chosen`) when it can run here,
    /// whatever the session runs; when it can't, no other: the call
    /// doesn't start, and says why and what to do (`VoiceMindProblem`).
    /// Until 2026-12-15 a chosen agent that couldn't run fell back to the
    /// session's rule, saying nothing, and a call at work sent its words to
    /// another provider than the one picked. With none chosen, the rule of
    /// "Same as the session" (`choose`), and when the session's agent is
    /// one of the five and couldn't be used, why (`because`), for the
    /// call's ready line. `problems`: why each engine looked for couldn't
    /// be used.
    static func pick(agent: String?, chosen: VoiceMindEngine?, canRun: (VoiceMindEngine) -> Bool,
                     problems: [VoiceMindEngine: VoiceMindProblem]) -> VoiceMindPick {
        if let chosen {
            guard canRun(chosen) else {
                return .refuse((problems[chosen] ?? .notFound).chosenMessage(chosen))
            }
            return .think(chosen, because: nil)
        }
        let own = agent.flatMap(VoiceMindEngine.init(rawValue:))
        guard let engine = choose(agent: agent, canRun: canRun) else {
            // The problem worth telling: the session's agent's, else the
            // first in `order` that is more than "not installed".
            let told = ([own].compactMap { $0 } + order).first { problems[$0].map { $0 != .notFound } ?? false }
            return .refuse(told.flatMap { engine in problems[engine].map { noneMessage(cant: engine, $0) } } ?? noneMessage)
        }
        guard let own, own != engine, let problem = problems[own] else { return .think(engine, because: nil) }
        return .think(engine, because: problem.clause(own))
    }

    /// Whether a mind kept from the last call (`engine` on `model`) may
    /// carry on into a new one: only as a fresh start would have it, the
    /// agent chosen in Settings (`chosen`, if any) on its model
    /// (`chosenModel`, nil for its default, always nil with none chosen).
    /// Otherwise it is ended and the call starts afresh, so a chosen agent
    /// that can't run refuses the call (`pick`). Until the review of
    /// 2026-12-15 a kept Claude Code carried on for half an hour after Pi
    /// was picked. With none chosen, a fresh start thinks with the
    /// session's agent (`sessionAgent`, when it is one of these), so a
    /// mind kept from another agent the session ran before is ended too.
    static func keptMindFits(engine: VoiceMindEngine?, model: String?, chosen: VoiceMindEngine?,
                             chosenModel: String?, sessionAgent: VoiceMindEngine? = nil) -> Bool {
        if let chosen, engine != chosen { return false }
        if chosen == nil, let sessionAgent, engine != sessionAgent { return false }
        return model == chosenModel
    }

    /// The engines' names as a sentence lists them, in `order`: "Claude Code,
    /// Pi and Codex", with `last` before the final one ("and", "or").
    static func nameList(excluding excluded: VoiceMindEngine? = nil, last: String) -> String {
        let names = order.filter { $0 != excluded }.map(\.name)
        return names.dropLast().joined(separator: ", ") + " \(last) " + (names.last ?? "")
    }

    /// What the card says when no engine can run.
    static var noneMessage: String {
        "A call needs \(nameList(last: "or")) installed. Install one, then call again."
    }

    /// What the card says when none can run and one that is here couldn't
    /// be used (`problem`: too old, no version, not signed in): what
    /// happened, how to fix it, or which others to install.
    static func noneMessage(cant engine: VoiceMindEngine, _ problem: VoiceMindProblem) -> String {
        "\(problem.fact(engine)) \(problem.fix(engine)), or install \(nameList(excluding: engine, last: "or")), then call again."
    }

    /// What the card says when this engine was found but didn't start
    /// (`VoiceBrain.start`): `what` went wrong, as its adapter says it,
    /// then what to do. A sign-in found missing only then
    /// (`OpenCodeMind.start`) gets the sign-in's words.
    func startFailure(_ what: String) -> String {
        let signIns = [VoiceMindLaunch.codexSignedOutMessage, VoiceMindLaunch.codexKeychainMessage,
                       VoiceMindLaunch.openCodeSignedOutMessage, VoiceMindLaunch.geminiSignedOutMessage]
        if signIns.contains(what) { return VoiceMindProblem.notSignedIn(what).chosenMessage(self) }
        let ended = (what.last.map { ".?!".contains($0) } ?? true) ? what : what + "."
        return "\(ended) Call again. If it happens again, check that \(command) works in a new terminal."
    }

    /// The package a script-run agent's file lives in, once its links are
    /// followed: how `agentCommand` knows `cli.js` is Pi's.
    private var package: String {
        switch self {
        case .claude: "@anthropic-ai/claude-code"
        case .pi: "pi-coding-agent"
        case .codex: "@openai/codex"
        case .opencode: "@opencode/cli"
        case .gemini: "@google/gemini-cli"
        }
    }

    /// The command the session's agent, this engine, runs as: what the
    /// kernel says its process runs (`executable`, `proc_pidpath`) and its
    /// arguments (`ProcessTable.arguments`: that path, then argv). A native
    /// agent is its executable (Claude Code's is named for its version,
    /// in `claude/versions`; OpenCode's is `opencode.exe` in its package's
    /// `bin`, named by the package); a script one (Pi, Codex's `codex.js`) runs
    /// under node or bun, and is the script argv names. Only an absolute
    /// path that is this engine's, by its name or its package: nil
    /// otherwise, and the command is looked for in the fixed places
    /// (`VoiceMinds.locate`). The security review of 1d8df1b2: the
    /// session's `PATH` could name a `pi` a project planted.
    static func agentCommand(_ engine: VoiceMindEngine, executable: String?, arguments: [String]) -> String? {
        guard let running = executable ?? arguments.first, running.hasPrefix("/") else { return nil }
        let name = (running as NSString).lastPathComponent
        func isThis(_ path: String) -> Bool {
            guard path.hasPrefix("/") else { return false }
            if (path as NSString).lastPathComponent == engine.command { return true }
            return URL(fileURLWithPath: path).resolvingSymlinksInPath().path.contains("/\(engine.package)/")
        }
        if ["node", "bun", "deno"].contains(name) || name.hasPrefix("node") {
            // [the executable, argv0, the interpreter's options..., the script, ...]
            guard let script = arguments.dropFirst(2).first(where: { !$0.hasPrefix("-") }) else { return nil }
            return isThis(script) ? script : nil
        }
        if engine == .claude, running.contains("/claude/versions/") { return running }
        return isThis(running) ? running : nil
    }

    /// The folders a command may be found in for a call (`VoiceMinds.locate`):
    /// Wortel's own `PATH`, then `fixed`, each only when absolute, not a
    /// `node_modules` folder, and not in `excluded` (the session's folders
    /// and their repositories) or under one: never the session agent's
    /// `PATH`, which a project's `.envrc` or a relative entry can point
    /// into the project (the security review of 1d8df1b2).
    static func searchPlaces(path: String?, fixed: [String], excluding excluded: [String]) -> [String] {
        var places: [String] = []
        for place in (path ?? "").split(separator: ":").map(String.init) + fixed where isTrusted(place, excluding: excluded) {
            let clean = URL(fileURLWithPath: place).standardizedFileURL.path
            if !places.contains(clean) { places.append(clean) }
        }
        return places
    }

    /// Whether a command at `path`, or a folder, may be run for a call:
    /// absolute, no `node_modules`, outside `excluded`.
    static func isTrusted(_ path: String, excluding excluded: [String]) -> Bool {
        guard path.hasPrefix("/") else { return false }
        let clean = URL(fileURLWithPath: path).standardizedFileURL.path
        guard !clean.split(separator: "/").contains("node_modules") else { return false }
        for folder in excluded where folder.hasPrefix("/") {
            let root = URL(fileURLWithPath: folder).standardizedFileURL.path
            guard root != "/" else { continue }
            if clean == root || clean.hasPrefix(root + "/") { return false }
        }
        return true
    }

    /// Whether `folder` is `home` or a folder above it ("/", "/Users").
    static func holdsHome(_ folder: String, home: String) -> Bool {
        let folder = URL(fileURLWithPath: folder).standardizedFileURL.path
        let home = URL(fileURLWithPath: home).standardizedFileURL.path
        return home == folder || home.hasPrefix(folder == "/" ? "/" : folder + "/")
    }

    /// The repository `folder` is in: the nearest folder up from it with a
    /// `.git`, never the home folder or `/` (a home kept in git would put
    /// every install folder in it). Nil when there is none.
    static func repositoryRoot(of folder: String, home: String) -> String? {
        var url = URL(fileURLWithPath: folder).standardizedFileURL
        let home = URL(fileURLWithPath: home).standardizedFileURL.path
        while url.path != "/" && url.path != home {
            if FileManager.default.fileExists(atPath: url.appendingPathComponent(".git").path) { return url.path }
            url.deleteLastPathComponent()
        }
        return nil
    }

    /// The first dotted version in a `--version` answer: "1.10.0",
    /// "codex-cli 0.174.0", "2.1.346 (Claude Code)".
    static func version(in output: String) -> [Int]? {
        guard let range = output.range(of: #"\d+(\.\d+)+"#, options: .regularExpression) else { return nil }
        return output[range].split(separator: ".").compactMap { Int($0) }
    }

    /// Whether `version` is at least `minimum`, part by part.
    static func isNewEnough(_ version: [Int], minimum: [Int]) -> Bool {
        for index in 0..<max(version.count, minimum.count) {
            let have = index < version.count ? version[index] : 0
            let need = index < minimum.count ? minimum[index] : 0
            if have != need { return have > need }
        }
        return true
    }
}

/// Why an engine can't think for a call here, found as it was looked for
/// (`VoiceMinds.lookUp`) and kept for the app's run (`VoiceMinds.problems`),
/// so the call and Settings can each say it. Until 2026-12-15 there was one
/// line per engine for all of these ("Pi isn't here, or is older than
/// 1.9"), and on a work laptop nobody could tell which it was. Never a
/// path, a user name or a file name: a path holds the user's name.
enum VoiceMindProblem: Error, Equatable, Sendable {
    /// The command wasn't found anywhere a call may take it from.
    case notFound
    /// Its `--version` said `version`, older than `minimum`.
    case tooOld(version: [Int], minimum: [Int])
    /// Its `--version` failed, or said no version.
    case versionUnreadable
    /// Found and new enough, but it can't sign in for a call: the sign-in's
    /// own sentence (`VoiceMindLaunch.codexSignedOutMessage` and the rest).
    case notSignedIn(String)

    /// Of two problems met in turn looking for one engine, the one to tell:
    /// the first, unless it was only "not found" there.
    func then(_ later: VoiceMindProblem) -> VoiceMindProblem {
        self == .notFound ? later : self
    }

    /// A version as it is said: "1.9", "0.174", "2.4.3", "1.8.1". Zeros
    /// at the end are left off, down to two parts.
    static func spoken(_ version: [Int]) -> String {
        var parts = version
        while parts.count > 2, parts.last == 0 { parts.removeLast() }
        return parts.map(String.init).joined(separator: ".")
    }

    /// What happened, in a sentence.
    func fact(_ engine: VoiceMindEngine) -> String {
        switch self {
        case .notFound:
            "\(engine.name) isn\u{2019}t installed here."
        case .tooOld(let version, let minimum):
            "\(engine.name) here is version \(Self.spoken(version)), and a call needs \(Self.spoken(minimum)) or later."
        case .versionUnreadable:
            "\(engine.name) didn\u{2019}t say its version when Wortel asked, so a call can\u{2019}t use it."
        case .notSignedIn(let sentence):
            sentence
        }
    }

    /// What to do about it, without its full stop: "Update Pi".
    func fix(_ engine: VoiceMindEngine) -> String {
        switch self {
        case .notFound: "Install \(engine.name)"
        case .tooOld: "Update \(engine.name)"
        case .versionUnreadable: "Check that \(engine.command) --version works in a new terminal"
        case .notSignedIn(let sentence) where sentence == VoiceMindLaunch.codexKeychainMessage:
            "Set Codex to keep its sign-in in a file and sign in again"
        case .notSignedIn: "Sign in to \(engine.name)"
        }
    }

    /// Why, after "because", as the ready line says it when a call thinks
    /// with another agent than the session's (`VoiceMindEngine.pick`).
    func clause(_ engine: VoiceMindEngine) -> String {
        switch self {
        case .versionUnreadable: return "\(engine.name) here didn\u{2019}t say its version"
        default:
            let fact = fact(engine)
            return fact.hasSuffix(".") ? String(fact.dropLast()) : fact
        }
    }

    /// What the card says when `engine`, the agent chosen in Settings,
    /// can't be used: what happened, how to fix it, and where to pick
    /// another.
    func chosenMessage(_ engine: VoiceMindEngine) -> String {
        let elsewhere = "or pick another agent in Settings, Voice."
        if self == .notFound {
            return "\(engine.name), the agent picked in Settings, isn\u{2019}t installed here. Install it, \(elsewhere)"
        }
        return "\(fact(engine)) \(fix(engine)), \(elsewhere)"
    }
}

/// What a call thinks with (`VoiceMindEngine.pick`), or why it can't start.
enum VoiceMindPick: Equatable {
    /// This engine. `because`: why it isn't the session's own agent, when
    /// that is one of the five and couldn't be used; said on the ready line.
    case think(VoiceMindEngine, because: String?)
    /// No call: what happened and what to do.
    case refuse(String)
}

// MARK: Models

/// A model one engine can be asked to use: the id it is passed as, and
/// the name the menu shows.
struct VoiceMindModel: Equatable, Sendable {
    let id: String
    let name: String
}

enum VoiceMindModels {
    /// Claude Code's aliases, which always mean the newest of each, so no
    /// list here goes out of date (the hard-coded 5.5 ids it replaced did).
    static let claude = [
        VoiceMindModel(id: "haiku", name: "Haiku"),
        VoiceMindModel(id: "sonnet", name: "Sonnet"),
        VoiceMindModel(id: "opus", name: "Opus"),
    ]

    /// What the menu calls an engine's own default: no model is passed, and
    /// the agent uses whatever it is set to use.
    static func defaultName(_ engine: VoiceMindEngine) -> String {
        "\(engine.name)\u{2019}s default"
    }

    /// The name of a stored model id: Claude's aliases by name, an id kept
    /// from before the aliases ("claude-sonnet-5-5") as "Sonnet 5.5", any
    /// other as it is.
    static func name(of id: String, engine: VoiceMindEngine) -> String {
        if engine == .claude {
            if let alias = claude.first(where: { $0.id == id }) { return alias.name }
            let parts = id.split(separator: "-")
            if parts.count >= 3, parts[0] == "claude", let family = claude.first(where: { $0.id == parts[1] }) {
                let version = parts[2...].prefix { $0.allSatisfy(\.isNumber) && $0.count <= 2 }
                return version.isEmpty ? family.name : "\(family.name) \(version.joined(separator: "."))"
            }
        }
        return id
    }

    /// Pi's models from `pi --offline --list-models`: a table whose first
    /// two columns are the provider and the model id, under a header line.
    /// Passed back as `provider/id`, as `--model` takes it. Empty when
    /// nothing in it reads as a model (no models set up, or a format of a
    /// later Pi): the menu then offers only Pi's default.
    static func pi(fromList output: String) -> [VoiceMindModel] {
        var models: [VoiceMindModel] = []
        var seen = Set<String>()
        // Only the rows under the table's header: anything else Pi prints
        // ("No models available…") is no model.
        var inTable = false
        for line in output.split(whereSeparator: \.isNewline) {
            let columns = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard columns.count >= 2 else { continue }
            let provider = String(columns[0]), model = String(columns[1])
            if provider == "provider" && model == "model" { inTable = true; continue }
            guard inTable, provider.allSatisfy({ $0.isLetter || $0.isNumber || "-_.".contains($0) }),
                  !model.contains(" "), !model.isEmpty else { continue }
            let id = "\(provider)/\(model)"
            guard seen.insert(id).inserted else { continue }
            models.append(VoiceMindModel(id: id, name: id))
        }
        return models
    }

    /// OpenCode's models from `opencode models`, run as a call's would be
    /// (`VoiceMindLaunch.openCodeEnvironment`): a line each, `provider/model`,
    /// as a call's session takes it (`VoiceMindLaunch.openCodeModel`).
    /// Anything else it prints (an error, a notice) is no model.
    static func opencode(fromList output: String) -> [VoiceMindModel] {
        var models: [VoiceMindModel] = []
        var seen = Set<String>()
        for line in output.split(whereSeparator: \.isNewline) {
            let id = line.trimmingCharacters(in: .whitespaces)
            guard VoiceMindLaunch.openCodeModel(id) != nil, isModelID(id), seen.insert(id).inserted else { continue }
            models.append(VoiceMindModel(id: id, name: id))
        }
        return models
    }

    /// Gemini CLI's models from `session/new`'s `models.availableModels`:
    /// each by its id and name, as `-m` takes the id. Its own `auto` is
    /// among them, the default of a Gemini CLI whose settings name no model.
    static func gemini(fromAvailable list: [[String: Any]]) -> [VoiceMindModel] {
        var models: [VoiceMindModel] = []
        var seen = Set<String>()
        for item in list {
            guard let id = item["modelId"] as? String, isModelID(id), seen.insert(id).inserted else { continue }
            let name = (item["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? id
            models.append(VoiceMindModel(id: id, name: name))
        }
        return models
    }

    /// Codex's models from the app-server's `model/list` result: those it
    /// doesn't hide from its own picker, by their display name.
    static func codex(fromList result: [String: Any]) -> [VoiceMindModel] {
        guard let data = result["data"] as? [[String: Any]] else { return [] }
        return data.compactMap { model in
            guard model["hidden"] as? Bool != true,
                  let id = (model["model"] as? String) ?? (model["id"] as? String), !id.isEmpty else { return nil }
            let name = (model["displayName"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? id
            return VoiceMindModel(id: id, name: name)
        }
    }

    /// One line of the Agent or Model menu: its title, the id it sets (nil:
    /// "Same as the session" for the agent, the agent's default for the
    /// model) and whether it is the one in use.
    struct Choice: Equatable {
        let title: String
        let id: String?
        let isOn: Bool
    }

    static let sameAsSession = "Same as the session"
    static let agentsDefault = "The agent\u{2019}s default"

    /// The Agent menu: "Same as the session", then each agent that can run
    /// here in `VoiceMindEngine.order`. One chosen that can't run now is
    /// still there, checked, so the row shows what is stored rather than
    /// quietly changing it (`agentNote` says why it isn't used).
    static func agentMenu(engines: [VoiceMindEngine], chosen: VoiceMindEngine?) -> [Choice] {
        var choices = [Choice(title: sameAsSession, id: nil, isOn: chosen == nil)]
        for engine in VoiceMindEngine.order where engines.contains(engine) || engine == chosen {
            choices.append(Choice(title: engine.name, id: engine.rawValue, isOn: engine == chosen))
        }
        return choices
    }

    /// What the Agent row's pop-up shows.
    static func agentValue(chosen: VoiceMindEngine?) -> String {
        chosen?.name ?? sameAsSession
    }

    /// The Agent row's line under its name: what it does, or why the
    /// stored choice can't be used (`problem`, as last looked for:
    /// `VoiceMinds.problems`), and that no call starts until it can.
    /// `engines` is nil until Settings has looked for the agents here.
    static func agentNote(engines: [VoiceMindEngine]?, chosen: VoiceMindEngine?, problem: VoiceMindProblem? = nil) -> String {
        guard let engines else { return "Which agent thinks for a call." }
        if let chosen, !engines.contains(chosen) {
            let fact = problem?.fact(chosen) ?? "\(chosen.name) can\u{2019}t think for a call here."
            return "\(fact) A call can\u{2019}t start until that\u{2019}s fixed or another agent is picked."
        }
        if engines.isEmpty { return "No agent here can think for a call. Install \(VoiceMindEngine.nameList(last: "or"))." }
        return "With Same as the session, a call uses the session\u{2019}s agent, else the first of \(VoiceMindEngine.nameList(last: "and")) here."
    }

    /// The Model menu: the chosen agent's models, its default first. With
    /// "Same as the session" there is nothing to choose, each agent being
    /// on its own default. A stored model its list doesn't have (an id from
    /// before, a Pi model since removed, a list that couldn't be read) is
    /// still there, checked, so the menu shows what a call will use.
    static func modelMenu(chosen: VoiceMindEngine?, lists: [VoiceMindEngine: [VoiceMindModel]],
                          stored: String?) -> [Choice] {
        guard let chosen else { return [Choice(title: agentsDefault, id: nil, isOn: true)] }
        var models = chosen == .claude ? claude : lists[chosen] ?? []
        if let stored, !models.contains(where: { $0.id == stored }) {
            models.append(VoiceMindModel(id: stored, name: name(of: stored, engine: chosen)))
        }
        var choices = [Choice(title: defaultName(chosen), id: nil, isOn: stored == nil)]
        choices += models.map { Choice(title: $0.name, id: $0.id, isOn: $0.id == stored) }
        return choices
    }

    /// What the Model row's pop-up shows.
    static func modelValue(chosen: VoiceMindEngine?, stored: String?) -> String {
        guard let chosen else { return agentsDefault }
        return stored.map { name(of: $0, engine: chosen) } ?? defaultName(chosen)
    }

    /// How the ready line names the mind: "Sonnet, through Claude Code", or
    /// "Pi's default model" when none is set.
    static func describe(engine: VoiceMindEngine, model: String?) -> String {
        guard let model else { return "\(engine.name)\u{2019}s default model" }
        return "\(name(of: model, engine: engine)), through \(engine.name)"
    }

    /// The system prompt's first lines: what the mind is. It is the voice
    /// of the call, which the user may wake by `wake` ("hey Claude"),
    /// thinking with `engine` on `model` (the one chosen, else the agent's
    /// default when its settings say it, else unnamed). Until the review of
    /// 1d8df1b2 every engine was told "You are Claude", and a mind on GPT
    /// asked what model it was said Claude.
    static func identity(engine: VoiceMindEngine, model: String?, wake: String) -> String {
        // The model's id can come from the session's shell (`ANTHROPIC_MODEL`),
        // which a project can set, so only an id-shaped value goes into the
        // prompt; anything else is told as "its default model".
        let thinking = model.flatMap { isModelID($0) ? $0 : nil }.map { "\(engine.name), on the model \(name(of: $0, engine: engine))" }
            ?? "\(engine.name), on its default model, whose name you aren\u{2019}t told"
        return """
            You are the voice of a live voice call with the user inside Wortel, their terminal app. \
            The user may call you by the wake phrase, \(wake): that is what wakes the call, not who you are. \
            You think with \(thinking). When asked what you are or which model you run on, say that, \
            and never claim to be a model you aren\u{2019}t.
            """
    }

    /// A model id as agents spell them ("claude-sonnet-5-5",
    /// "anthropic/claude-opus-4-8", "gpt-6-luna:high", "sonnet"): letters,
    /// digits and `._:/@-`, at most 100 characters.
    static func isModelID(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 100 && id.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.contains($0) && $0.isASCII || "._:/@-".unicodeScalars.contains($0)
        }
    }

    /// Pi's default model from its `settings.json`: "provider/model", or
    /// the model alone. Nil when it doesn't say.
    static func piDefault(settings: Data?) -> String? {
        guard let settings, let object = try? JSONSerialization.jsonObject(with: settings) as? [String: Any],
              let model = (object["defaultModel"] as? String).flatMap({ $0.isEmpty ? nil : $0 }) else { return nil }
        guard let provider = (object["defaultProvider"] as? String).flatMap({ $0.isEmpty ? nil : $0 }) else { return model }
        return "\(provider)/\(model)"
    }

    /// Gemini CLI's default model from its `settings.json`: `model.name`.
    /// Nil when it names none, or not an id (then Gemini CLI's own `auto`).
    static func geminiDefault(settings: Data?) -> String? {
        guard let settings, let object = try? JSONSerialization.jsonObject(with: settings) as? [String: Any],
              let name = (object["model"] as? [String: Any])?["name"] as? String, isModelID(name) else { return nil }
        return name
    }

    /// Claude Code's default model from its settings files, the last that
    /// sets `model` winning. Nil when none does.
    static func claudeDefault(settings: [Data]) -> String? {
        settings.compactMap { data in
            (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["model"] as? String
        }.last { !$0.isEmpty }
    }
}

// MARK: What Settings keeps

/// The two choices of Settings, Voice, Thinking: the agent a call thinks
/// with (none: "Same as the session") and that agent's model (none: its
/// own default). Foundation only, on a `UserDefaults` it is given, so the
/// tests can hold it. The model belongs to the agent: it is cleared when
/// the agent changes, and ignored with no agent chosen.
enum VoiceMindStore {
    static let agentKey = "VoiceCallMindAgent"
    static let modelKey = "VoiceCallMindModel"
    /// The one model of before the agent was chosen, Claude's: kept under
    /// this key until the first read (`migrate`).
    static let oldModelKey = "VoiceCallModel"
    /// The per-agent keys of the step before this one, dropped unread.
    static let oldAgentModelKeys = ["VoiceCallModel.claude", "VoiceCallModel.pi", "VoiceCallModel.codex"]
    /// An explicit model chosen before agents were (a Claude id, the key
    /// it had), becomes Claude Code with that model; nothing else moves.
    /// The old keys go either way, so "Same as the session" is never
    /// turned back into Claude Code by them. Idempotent.
    static func migrate(_ defaults: UserDefaults = .standard) {
        let old = defaults.string(forKey: oldModelKey).flatMap { $0.isEmpty ? nil : $0 }
        if let old, defaults.object(forKey: agentKey) == nil {
            defaults.set(VoiceMindEngine.claude.rawValue, forKey: agentKey)
            defaults.set(old, forKey: modelKey)
        }
        for key in [oldModelKey] + oldAgentModelKeys where defaults.object(forKey: key) != nil {
            defaults.removeObject(forKey: key)
        }
    }

    static func agent(_ defaults: UserDefaults = .standard) -> VoiceMindEngine? {
        migrate(defaults)
        return defaults.string(forKey: agentKey).flatMap(VoiceMindEngine.init(rawValue:))
    }

    /// The chosen agent's model, nil for its default (and with no agent).
    static func model(_ defaults: UserDefaults = .standard) -> String? {
        guard agent(defaults) != nil else { return nil }
        return defaults.string(forKey: modelKey).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Nil goes back to "Same as the session". A different agent starts on
    /// its own default model.
    static func setAgent(_ engine: VoiceMindEngine?, _ defaults: UserDefaults = .standard) {
        let before = agent(defaults)
        if let engine { defaults.set(engine.rawValue, forKey: agentKey) } else { defaults.removeObject(forKey: agentKey) }
        if before != engine { defaults.removeObject(forKey: modelKey) }
    }

    /// Nil goes back to the agent's default.
    static func setModel(_ id: String?, _ defaults: UserDefaults = .standard) {
        guard agent(defaults) != nil, let id, !id.isEmpty else {
            defaults.removeObject(forKey: modelKey)
            return
        }
        defaults.set(id, forKey: modelKey)
    }
}

// MARK: Starting each

/// The command line and opening messages of each engine's mind. Every one
/// runs in an empty folder of its own, saves no session, reads no project
/// or user instructions, skills or plugins, and has its own coding tools
/// off, so the tools it has are Wortel's (`VoiceToolServer`).
enum VoiceMindLaunch {
    /// The names the tool server's URL and token reach Pi's extension and
    /// Codex's config by. The token never goes on a command line, where
    /// `ps` shows it: Claude Code reads it from a file (`claude`).
    static let urlVariable = "WORTEL_VOICE_MCP_URL"
    static let tokenVariable = "WORTEL_VOICE_MCP_TOKEN"

    /// `claude -p`, streaming both ways, as the call has always run it
    /// (`VoiceBrain`'s measurements): `--model` only when one is set, else
    /// Claude Code's own default (until 2026-12-14 Wortel passed Sonnet).
    /// `mcpConfig` is the path of the tool server's config, written into
    /// the call's folder readable by the user alone (`claudeConfigName`,
    /// `writePrivate`): until the review of 1d8df1b2 it was the JSON itself,
    /// the token in it on the command line.
    static func claude(system: String, mcpConfig: String, tools: [String], model: String?) -> [String] {
        var arguments = [
            "-p",
            "--input-format", "stream-json",
            "--output-format", "stream-json",
            "--include-partial-messages",
            "--verbose",
        ]
        if let model { arguments += ["--model", model] }
        arguments += [
            "--effort", "low",
            "--tools", "",
            "--setting-sources", "",
            "--strict-mcp-config",
            "--mcp-config", mcpConfig,
            "--allowedTools", tools.map { "mcp__\(serverName)__\($0)" }.joined(separator: ","),
            "--no-session-persistence",
            "--system-prompt", system,
        ]
        return arguments
    }

    static let claudeConfigName = "mcp.json"

    static let serverName = "wortel"

    /// `pi --mode rpc`: one process for the call, a JSON command a line on
    /// stdin and its events on stdout. The user's Pi as they set it up
    /// (the owner, 2026-12-14): their packages, extensions and settings,
    /// through an agent folder of the call's own that mirrors theirs
    /// (`--agent-dir`, `makePiAgentDir`), and their shell's environment
    /// (`VoiceMindEnvironment.pi`). Until then `--no-extensions` and a
    /// settings file of a few keys left out a work setup that reaches its
    /// model through a package's extension, and the call said Pi wasn't
    /// logged in. What still differs from their Pi: none of their MCP
    /// servers (no `mcp.json` in the call's folder, and the extension file,
    /// `piExtension`, turns off the servers their extensions register),
    /// only Wortel's tools (`--tools mcp__wortel__*` hides every
    /// extension's tool too), served through Pi's built-in MCP, which is on
    /// by default and kept on by the settings (`piSettings`); an empty
    /// folder, no skill, prompt template, theme or context file, no session
    /// saved, nothing installed at startup (`--offline`). Wortel's
    /// extension comes first (`-e`, before every package's and the
    /// built-in ones), so it acts before the built-in MCP starts servers.
    /// Never `-p`: print mode waits for ever on an inherited stdin pipe
    /// (measured 2026-12-14, Pi 1.10.0).
    static func pi(system: String, agentDir: String, extensionPath: String, model: String?) -> [String] {
        var arguments = [
            "--mode", "rpc",
            "--agent-dir", agentDir,
            "--no-session",
            "--offline",
            "-e", extensionPath,
            "--tools", "mcp__\(serverName)__*",
            "--no-skills",
            "--no-context-files",
            "--no-prompt-templates",
            "--no-themes",
            "--no-approve",
            "--thinking", "low",
        ]
        if let model { arguments += ["--model", model] }
        arguments += ["--system-prompt", system]
        return arguments
    }

    /// `pi --list-models` as a call would see them: the same agent folder,
    /// the user's extensions loaded (a provider a package of theirs adds
    /// is one a call reaches), nothing else of a call's.
    static func piListModels(agentDir: String) -> [String] {
        ["--agent-dir", agentDir, "--offline", "--no-skills", "--no-context-files",
         "--no-prompt-templates", "--no-themes", "--list-models"]
    }

    /// The extension Pi loads first: Wortel's tool server, its tools
    /// declared to the model as Pi's own are (`direct`: otherwise they hide
    /// behind Pi's codemode tool).
    ///
    /// Its URL and token come from the environment and are taken out of it
    /// at once, so nothing Pi starts later (a server, an extension's
    /// process) inherits the token; kept on `globalThis`, as Pi may load
    /// the file twice in one process.
    ///
    /// When the session starts, before the built-in MCP connects anything
    /// (this extension's handler runs first, `pi`), every server another
    /// extension registered is named in the call folder's own `mcp.json`,
    /// turned off: Pi lets an `mcp.json` entry stand over a registered
    /// server of the same name, and connects none that is off (Pi 1.10.0's
    /// `extensions/mcp`, read 2026-12-14). One registered later in the
    /// session is not caught: Pi offers no way to refuse it, and its tools
    /// stay hidden by `--tools`.
    ///
    /// It also answers every question an extension asks the user
    /// (`piDialogs`) as Pi does when it is cancelled, from the first
    /// `session_start` handler, which is this one: Pi in RPC mode reads no
    /// input until every `session_start` handler has returned, so a
    /// question awaited there can't be answered from outside, and a call
    /// whose Pi had one never started (measured 2026-12-14, Pi 1.9.0 and
    /// 1.10.0: with nothing else running Pi ended with status 0, else it
    /// waited for ever, and with a `timeout` it waited that long, its
    /// answer lost).
    static let piExtension = """
        // Written by Wortel for a voice call's mind, and removed when the call ends.
        import { writeFileSync } from "node:fs";
        import { join } from "node:path";

        const call = ((globalThis as any).__wortelVoiceCall ??= {
          url: process.env.\(urlVariable),
          token: process.env.\(tokenVariable),
        });
        delete process.env.\(urlVariable);
        delete process.env.\(tokenVariable);

        export default function (pi: any) {
          pi.registerMcpServer("\(serverName)", {
            url: call.url,
            headers: { Authorization: `Bearer ${call.token}` },
            exposure: "direct",
          });
          pi.on("session_start", (_event: any, ctx: any) => {
            // Nobody sees an extension's question, and in RPC mode Pi reads no
            // input until every session_start handler has returned, so one
            // awaited there could never be answered. Each dialog answers as
            // Pi does when cancelled, before any other extension asks.
            const ui = ctx?.ui;
            if (ui) {
              const declined: Record<string, unknown> = \(piDeclinedAnswers);
              for (const name of Object.keys(declined)) {
                try { ui[name] = async () => declined[name]; } catch {}
              }
            }
            const others = pi.getMcpServers().filter((server: any) => server.name !== "\(serverName)");
            const folder = process.env.PI_CODING_AGENT_DIR;
            if (others.length === 0 || !folder) return;
            const mcpServers: Record<string, unknown> = {};
            for (const server of others) mcpServers[server.name] = { url: "http://127.0.0.1:9/", enabled: false };
            writeFileSync(join(folder, "mcp.json"), JSON.stringify({ mcpServers }), { mode: 0o600 });
          });
        }

        """

    /// The command that asks Pi for its state, and costs nothing: its
    /// answer comes only once Pi reads input, which is after every
    /// extension's `session_start` has returned (`pi --mode rpc`, 1.10.0).
    static let piReadyProbe: [String: Any] = ["type": "get_state", "id": "wortel-ready"]

    /// Whether `object` is the answer to `piReadyProbe`.
    static func isPiReady(_ object: [String: Any]) -> Bool {
        object["type"] as? String == "response" && object["id"] as? String == piReadyProbe["id"] as? String
    }

    /// The dialogs of Pi's extension UI (`ctx.ui`), each with what Pi gives
    /// an extension when the person cancels it: `undefined`, or
    /// `false` for a confirm. The extension answers them itself
    /// (`piExtension`), and the call cancels any that still reach it
    /// (`piUIAnswer`).
    static let piDialogs: [(method: String, declined: String)] = [
        ("select", "undefined"), ("confirm", "false"), ("input", "undefined"), ("editor", "undefined"),
    ]

    /// `piDialogs` as the object literal the extension's code takes.
    private static var piDeclinedAnswers: String {
        "{ " + piDialogs.map { "\($0.method): \($0.declined)" }.joined(separator: ", ") + " }"
    }

    /// The answer to an extension's request for the user (Pi's RPC
    /// extension UI, `docs/rpc-extension-ui.md` in Pi 1.10.0): a dialog
    /// (`piDialogs`) is cancelled at once, so an extension of the user's
    /// never holds the call waiting on a question nobody sees; Pi gives it
    /// `undefined`, or `false` for a confirm. Wortel's extension answers
    /// them first (`piExtension`); this catches any that still arrives.
    /// Nil for the rest (a notice, a status, a widget), which want no answer.
    static func piUIAnswer(_ request: [String: Any]) -> [String: Any]? {
        guard request["type"] as? String == "extension_ui_request", let id = request["id"] as? String,
              piDialogs.contains(where: { $0.method == request["method"] as? String }) else { return nil }
        return ["type": "extension_ui_response", "id": id, "cancelled": true]
    }

    // MARK: Pi's agent folder

    /// What a call's Pi agent folder doesn't take of the user's: their MCP
    /// servers and what Pi keeps of them (`mcp.json`, `mcp-auth.json`,
    /// `mcp-cache.json`, `mcp-onboarding.json`, `mcp.log`, and whatever
    /// `mcp` file comes next), their saved sessions, and `settings.json`,
    /// which is a copy (`piSettings`).
    static func isPiUnlinked(_ name: String) -> Bool {
        name == "settings.json" || name == "sessions" || name.hasPrefix("mcp.") || name.hasPrefix("mcp-")
    }

    /// What a call's Pi leaves out of the user's `settings.json`: how MCP
    /// tools are presented (`codemode`: "only" would hide Wortel's direct
    /// tools) and where sessions are saved.
    static let piUnsharedSettings: Set<String> = ["codemode", "sessionDir"]

    /// The settings that list files, whose relative entries Pi reads
    /// against the agent folder.
    private static let piPathSettings = ["packages", "extensions", "skills", "prompts", "themes"]

    /// A call's Pi agent folder at `folder`, mirroring the user's (`user`):
    /// every entry of theirs linked, never copied (login, models, the
    /// providers' model lists an `--offline` Pi can't fetch again,
    /// extensions, installed packages, `bin`, trust), except
    /// `isPiUnlinked`'s, and a `settings.json` of theirs, 0600, as
    /// `piSettings` makes it. A refreshed login lands in their own
    /// `auth.json`: Pi 1.10.0 writes it with `writeFileSync` on the path,
    /// which follows the link, and takes its lock on the resolved file,
    /// "so symlinked aliases of auth.json share one lock" (its own comment,
    /// `core/auth-storage.js`, read 2026-12-14).
    static func makePiAgentDir(_ folder: URL, user: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        for name in (try? manager.contentsOfDirectory(atPath: user.path)) ?? [] where !isPiUnlinked(name) {
            try manager.createSymbolicLink(at: folder.appendingPathComponent(name),
                                           withDestinationURL: user.appendingPathComponent(name))
        }
        let settings = piSettings(VoiceMindEnvironment.readSettings(user.appendingPathComponent("settings.json")), user: user)
        try writePrivate(settings, to: folder.appendingPathComponent("settings.json"))
    }

    /// The user's `settings.json` (its bytes) as a call's Pi takes it:
    /// whole but `piUnsharedSettings`, an entry that turns off the built-in
    /// MCP taken out and one that turns it on added (Wortel's tools come
    /// through it), and a listed path that leaves the agent folder (`../`)
    /// made absolute from theirs (`user`), as the call's folder is
    /// elsewhere and the rest of theirs is linked into it.
    static func piSettings(_ data: Data?, user: URL) -> Data {
        var object = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        for key in piUnsharedSettings { object.removeValue(forKey: key) }
        for key in piPathSettings {
            guard let list = object[key] as? [Any] else { continue }
            object[key] = list.map { entry -> Any in
                if let path = entry as? String { return piPath(path, user: user) }
                if var package = entry as? [String: Any], let source = package["source"] as? String {
                    package["source"] = piPath(source, user: user)
                    return package
                }
                return entry
            }
        }
        let extensions = (object["extensions"] as? [Any] ?? []).filter { entry in
            guard let path = entry as? String else { return true }
            return !["-builtin:mcp", "!builtin:mcp"].contains(path)
        }
        object["extensions"] = extensions + ["+builtin:mcp"]
        return (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data("{}".utf8)
    }

    /// `path`, an entry of a settings list, absolute from `user` when it
    /// climbs out of the agent folder, its `+`, `-` or `!` kept.
    private static func piPath(_ path: String, user: URL) -> String {
        let mark = path.first.map { "+-!".contains($0) } == true ? String(path.prefix(1)) : ""
        let rest = String(path.dropFirst(mark.count))
        guard rest == ".." || rest.hasPrefix("../") else { return path }
        return mark + user.appendingPathComponent(rest).standardizedFileURL.path
    }

    // MARK: OpenCode (2026-12-14)

    /// `opencode serve --stdio`: OpenCode's own server, private to the call,
    /// on 127.0.0.1 and a port of its choosing, which it prints as one line
    /// (`{"url": …}`) and which ends when its stdin closes (measured with
    /// 2.4.3: 0.04 s). Its API wants the password the environment gives it
    /// (`OPENCODE_SERVER_PASSWORD`, basic auth as `openCodeUser`), never one
    /// on the command line. `opencode run` gives a reply only whole, and
    /// without `--standalone` it hands the run to the user's background
    /// service, which takes none of a call's settings.
    static let openCodeArguments = ["serve", "--stdio", "--hostname", "127.0.0.1", "--port", "0"]
    static let openCodeUser = "opencode"
    /// The agent the call's config defines, and the session's title.
    static let openCodeAgent = "wortel-voice"
    static let openCodeTitle = "Wortel voice call"
    static let openCodeConfigName = "opencode.json"
    static let openCodePromptName = "system.md"

    /// What the call's OpenCode may do: nothing but Wortel's tools
    /// (`wortel_*`), and its `read`, held to the call's empty folder
    /// (`work`). Every one of its own tools off was the plan, but then
    /// OpenCode's hosted free models refused every turn
    /// ("Free usage limit reached", 429) while the same request with `read`
    /// in it was answered (measured 2026-12-14, 2.4.3), so it stays, as
    /// Codex's `apply_patch` stays, held by its read-only sandbox. A read
    /// outside the folder is refused as `external_directory`.
    ///
    /// OpenCode takes the last rule that matches, in the order the file
    /// gives them, so `"*"` must come first in each: `.sortedKeys` puts it
    /// there (`*` sorts before every letter and before `/`), and a test
    /// reads the written file's order (`testOpenCodePermissionOrder`).
    static func openCodePermission(work: String) -> [String: Any] {
        ["*": "deny", "read": ["*": "deny", "\(work)/*": "allow"], "\(serverName)_*": "allow"]
    }

    /// The call's config (`OPENCODE_CONFIG`, a file readable by the user
    /// alone): the user's routing (`openCodeRouting`), Wortel's tool server
    /// as its one MCP server, its token by name (`{env:…}`, OpenCode's own
    /// substitution), the permission above, sharing off, and an agent whose
    /// prompt is the file at `promptFile`. The prompt goes by file, not
    /// inline: OpenCode fills `{env:…}` and `{file:…}` in the config's
    /// text, and a session's name in the prompt could have read a file
    /// into it; a file's text is taken as it is (both measured 2026-12-14).
    static func openCodeConfig(promptFile: String, url: String, work: String, routing: [String: Any]) -> Data {
        var config = routing
        let permission = openCodePermission(work: work)
        config["$schema"] = "https://opencode.ai/config.json"
        config["share"] = "disabled"
        config["mcp"] = [serverName: [
            "type": "remote", "url": url, "enabled": true,
            "headers": ["Authorization": "Bearer {env:\(tokenVariable)}"],
        ] as [String: Any]]
        config["permission"] = permission
        config["agent"] = [openCodeAgent: ["mode": "primary", "prompt": "{file:\(promptFile)}", "permission": permission] as [String: Any]]
        // Slashes as they are: `{file:/a/b}` is read from the text.
        return (try? JSONSerialization.data(withJSONObject: config, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data("{}".utf8)
    }

    /// A model as OpenCode names it, `provider/model` (the model's own part
    /// may hold more slashes), as a session takes it. Nil for anything else.
    static func openCodeModel(_ id: String) -> (provider: String, model: String)? {
        guard let slash = id.firstIndex(of: "/") else { return nil }
        let provider = String(id[..<slash]), model = String(id[id.index(after: slash)...])
        guard !provider.isEmpty, !model.isEmpty, !provider.contains(where: \.isWhitespace),
              !model.contains(where: \.isWhitespace) else { return nil }
        return (provider, model)
    }

    /// What a call's OpenCode keeps of the user's own config files, each
    /// over the one before: which model, and how it reaches its providers.
    /// Not their MCP servers, plugins, agents, commands, instructions or
    /// permissions.
    static let openCodeRoutingKeys: Set<String> = [
        "model", "small_model", "provider", "enabled_providers", "disabled_providers",
    ]

    static func openCodeRouting(configs: [Data]) -> [String: Any] {
        var routing: [String: Any] = [:]
        for data in configs {
            guard let object = jsonc(data) else { continue }
            for (key, value) in object where openCodeRoutingKeys.contains(key) { routing[key] = value }
        }
        return routing
    }

    /// JSON with comments (`//`, `/* */`) and trailing commas, as OpenCode
    /// writes its `opencode.jsonc`: an object, or nil.
    static func jsonc(_ data: Data) -> [String: Any]? {
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] { return object }
        // Comments go first, then trailing commas: a comma followed by a
        // comment and then `}` is still a trailing comma.
        let bare = jsoncPass(Array(String(decoding: data, as: UTF8.self).unicodeScalars), dropComments: true)
        let text = jsoncPass(Array(bare), dropComments: false)
        return try? JSONSerialization.jsonObject(with: Data(String(text).utf8)) as? [String: Any]
    }

    /// One pass over JSONC outside strings: drops `//` and `/* */`
    /// comments, or else a comma with only space before the next `}` or `]`.
    private static func jsoncPass(_ text: [Unicode.Scalar], dropComments: Bool) -> String.UnicodeScalarView {
        var out = String.UnicodeScalarView()
        var index = 0
        var inString = false
        while index < text.count {
            let scalar = text[index]
            let next = index + 1 < text.count ? text[index + 1] : nil
            if inString {
                out.append(scalar)
                if scalar == "\\", let next { out.append(next); index += 2; continue }
                if scalar == "\"" { inString = false }
                index += 1
            } else if scalar == "\"" {
                inString = true
                out.append(scalar)
                index += 1
            } else if dropComments, scalar == "/", next == "/" {
                while index < text.count, text[index] != "\n" { index += 1 }
            } else if dropComments, scalar == "/", next == "*" {
                index += 2
                while index + 1 < text.count, !(text[index] == "*" && text[index + 1] == "/") { index += 1 }
                index += 2
            } else if !dropComments, scalar == "," {
                var ahead = index + 1
                while ahead < text.count, CharacterSet.whitespacesAndNewlines.contains(text[ahead]) { ahead += 1 }
                if ahead < text.count, text[ahead] == "}" || text[ahead] == "]" { index += 1; continue }
                out.append(scalar)
                index += 1
            } else {
                out.append(scalar)
                index += 1
            }
        }
        return out
    }

    static let openCodeSignedOutMessage = "OpenCode isn\u{2019}t signed in."

    /// Whether `opencode auth list --format json` names a login: a list
    /// with at least one integration. "[]" is none, as is anything else.
    static func openCodeSignedIn(authList output: String) -> Bool {
        guard let start = output.firstIndex(of: "["),
              let list = try? JSONSerialization.jsonObject(with: Data(output[start...].utf8)) as? [Any] else { return false }
        return !list.isEmpty
    }

    /// The conversations in OpenCode's list (`GET /api/session`) a sweep
    /// deletes: only one that is surely a call's own. Its folder is the
    /// call's folder exactly (`work`, both standardized), its title the
    /// call's (`openCodeTitle`), it has no parent, it is no mind's still
    /// running here (`live`), and it was made at least
    /// `openCodeSweepMinimumAge` ago, so a call starting at the same moment
    /// hasn't yet added its own to `live`. Anything else, or anything
    /// missing one of those, is never touched: the list comes from a server
    /// that may not filter by folder as asked (1.x kept every folder outside
    /// a repository in one "global" project), and it holds the user's own
    /// conversations (review of 8a348ba9). `waiting` counts the call's own
    /// that were too new, so a sweep that met one doesn't say it is done.
    static func openCodeLeftovers(_ list: [[String: Any]], work: String, live: Set<String>,
                                  now: Date) -> (delete: [String], waiting: Int) {
        let work = URL(fileURLWithPath: work).standardizedFileURL.path
        var delete: [String] = []
        var waiting = 0
        for item in list {
            guard let id = item["id"] as? String, OpenCodeStore.isConversation(id), !live.contains(id),
                  let directory = ((item["location"] as? [String: Any])?["directory"] ?? item["directory"]) as? String,
                  directory.hasPrefix("/"), URL(fileURLWithPath: directory).standardizedFileURL.path == work,
                  item["title"] as? String == openCodeTitle,
                  item["parentID"] == nil || item["parentID"] is NSNull,
                  let created = ((item["time"] as? [String: Any])?["created"] as? NSNumber)?.doubleValue else { continue }
            if now.timeIntervalSince1970 * 1000 - created >= openCodeSweepMinimumAge * 1000 {
                delete.append(id)
            } else {
                waiting += 1
            }
        }
        return (delete, waiting)
    }

    static let openCodeSweepMinimumAge: TimeInterval = 30

    /// Where an OpenCode call's conversation may still be: the database it
    /// was written to and the OpenCode that wrote it. Kept in the data
    /// folder from before the conversation is made until it is deleted, so
    /// Wortel's next launch sweeps one a crash or a quit left
    /// (`OpenCodeMind.sweepLeftovers`), and a launch with none runs nothing.
    struct OpenCodeTrace: Codable, Equatable {
        var database: String
        var executable: String
    }

    /// `traces` with `trace` in it, one per database (the newest OpenCode).
    static func openCodeTraces(_ traces: [OpenCodeTrace], adding trace: OpenCodeTrace) -> [OpenCodeTrace] {
        traces.filter { $0.database != trace.database } + [trace]
    }

    /// The traces in `data`: none when there is no file or it can't be read.
    static func openCodeTraces(in data: Data?) -> [OpenCodeTrace] {
        data.flatMap { try? JSONDecoder().decode([OpenCodeTrace].self, from: $0) } ?? []
    }

    // MARK: Gemini CLI (2026-12-14)

    /// `gemini --acp`: the Agent Client Protocol, JSON-RPC a line each way
    /// over stdio, one process for the call, ended by closing its stdin
    /// (measured with 0.73.0: its child goes with it). No extensions
    /// (`-e none`), and every tool call approved without asking
    /// (`--approval-mode yolo`: a question nobody sees would hold the turn
    /// for ever), though the only tools it has are Wortel's
    /// (`geminiSettings`). `-m` only when a model is set, else Gemini CLI's
    /// own default (`auto`, unless the user's settings name one). The
    /// tool server's token is in `session/new` (`geminiSession`), on stdin,
    /// never on a command line.
    static func gemini(model: String?) -> [String] {
        var arguments = ["--acp", "-e", "none", "--approval-mode", "yolo"]
        if let model { arguments += ["-m", model] }
        return arguments
    }

    static let geminiSettingsName = "settings.json"
    static let geminiPromptName = "system.md"
    static let geminiSignedOutMessage = "Gemini CLI isn\u{2019}t signed in."

    /// A context file's name nothing has, so no `GEMINI.md` of a folder
    /// above the call's is read.
    private static let geminiNoContextFile = "WORTEL-NO-CONTEXT-FILE.md"

    /// What Gemini CLI calls Wortel's tool: `mcp_<server>_<tool>`
    /// (`geminiToolName`). Its `tools.core` lists exactly these: with a
    /// wildcard the tools were shown to the model and every call refused
    /// (measured 2026-12-14, 0.73.0).
    static func geminiToolName(_ tool: String) -> String { "mcp_\(serverName)_\(tool)" }

    /// Wortel's tool a Gemini CLI tool call is for, from its call id
    /// (`mcp_wortel_check_agent__call_17784200289137505106`); nil for any
    /// other tool.
    static func geminiTool(callID: String) -> String? {
        let prefix = geminiToolName("")
        guard callID.hasPrefix(prefix), let end = callID.range(of: "__call_") else { return nil }
        let name = String(callID[callID.index(callID.startIndex, offsetBy: prefix.count)..<end.lowerBound])
        return name.isEmpty ? nil : name
    }

    /// How a call signs in, the user's own choice (`security.auth.selectedType`
    /// of their settings), else what Gemini CLI itself reads from the
    /// environment (`getAuthTypeFromEnv`, read from 0.73.0). Nil for neither.
    static func geminiAuthType(settings: Data?, environment: [String: String]) -> String? {
        let object = settings.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        if let chosen = (((object?["security"] as? [String: Any])?["auth"] as? [String: Any])?["selectedType"] as? String),
           !chosen.isEmpty { return chosen }
        func set(_ name: String) -> Bool { !(environment[name] ?? "").isEmpty }
        if environment["GOOGLE_GENAI_USE_GCA"] == "true" { return "oauth-personal" }
        if environment["GOOGLE_GENAI_USE_VERTEXAI"] == "true" { return "vertex-ai" }
        if set("GOOGLE_GEMINI_BASE_URL") { return "gateway" }
        if set("GEMINI_API_KEY") { return "gemini-api-key" }
        if environment["CLOUD_SHELL"] == "true" || environment["GEMINI_CLI_USE_COMPUTE_ADC"] == "true" {
            return "compute-default-credentials"
        }
        return nil
    }

    /// Whether the sign-in `authType` names is there for a call to use: an
    /// API key in `environment` (`GEMINI_API_KEY`), Google's cloud sign-in
    /// (`oauth_creds.json`, `hasCredentials`), Vertex AI's key or project
    /// and location, a gateway's address, or the machine's own
    /// credentials. Nothing of the key is read here, only that it is set.
    /// A key typed into Gemini CLI's own sign-in dialog is kept by it in the
    /// keychain: not seen here, so such a Gemini CLI isn't offered.
    static func geminiSignedIn(authType: String?, environment: [String: String], hasCredentials: Bool) -> Bool {
        func set(_ name: String) -> Bool { !(environment[name] ?? "").isEmpty }
        switch authType {
        case "gemini-api-key": return set("GEMINI_API_KEY")
        case "oauth-personal": return hasCredentials
        case "vertex-ai":
            return set("GOOGLE_API_KEY") || ((set("GOOGLE_CLOUD_PROJECT") || set("GOOGLE_CLOUD_PROJECT_ID")) && set("GOOGLE_CLOUD_LOCATION"))
        case "gateway": return set("GOOGLE_GEMINI_BASE_URL")
        case "compute-default-credentials": return true
        default: return false
        }
    }

    /// The call's `settings.json` (in its own `.gemini`, `GEMINI_CLI_HOME`):
    /// nothing of the user's but how it signs in (`authType`) and the model
    /// their settings name, and everything Gemini CLI would otherwise
    /// load or send turned off, each measured against 0.73.0 on
    /// 2026-12-14: usage statistics (it connected to play.googleapis.com by
    /// default), telemetry, checkpoints, updates, the context file and the
    /// directory tree, every MCP server but Wortel's, hooks, skills, the
    /// to-do tool, agents, memory, and the trust question for a folder.
    /// `tools.core` is Wortel's tools and nothing else. Thinking is low,
    /// as Claude Code's `--effort low` is (`geminiThinking`).
    static func geminiSettings(user: Data?, tools: [String], authType: String?) -> Data {
        var auth: [String: Any] = [:]
        if let authType { auth["selectedType"] = authType }
        var settings: [String: Any] = [
            "privacy": ["usageStatisticsEnabled": false],
            "telemetry": ["enabled": false],
            "general": ["checkpointing": ["enabled": false], "enableAutoUpdate": false],
            "context": ["fileName": geminiNoContextFile, "memoryBoundaryMarkers": [] as [String],
                        "includeDirectoryTree": false] as [String: Any],
            "mcp": ["allowed": [serverName]],
            "hooksConfig": ["enabled": false],
            "skills": ["enabled": false],
            "useWriteTodos": false,
            "experimental": ["enableAgents": false, "autoMemory": false],
            "security": ["folderTrust": ["enabled": false], "auth": auth] as [String: Any],
            "tools": ["core": tools.map(geminiToolName)],
            "modelConfigs": ["overrides": geminiThinking],
        ]
        if let model = VoiceMindModels.geminiDefault(settings: user) { settings["model"] = ["name": model] }
        return (try? JSONSerialization.data(withJSONObject: settings, options: [.sortedKeys])) ?? Data("{}".utf8)
    }

    /// Low thinking, for every model Gemini CLI offers: its own names for
    /// the two families of chat settings (`chat-base-3`, which the Gemini 3
    /// models and `auto`'s extend, and `chat-base-2.5`), which an override
    /// matches the way it matches a model's own name. Thoughts are not
    /// asked for. Measured with 0.73.0: a turn's first words came after 3.0
    /// to 3.9 s on `gemini-3.8-flash` and after 1.4 to 1.8 s with it, and
    /// the thought tokens were gone from its usage. The 2.5 family can't
    /// switch thinking off (128 is the least `gemini-2.5-pro` takes), and
    /// the key tried here was refused it ("no longer available to new
    /// users"), so that one was not tried.
    static let geminiThinking: [[String: Any]] = [
        ["match": ["model": "chat-base-3"],
         "modelConfig": ["generateContentConfig": ["thinkingConfig": ["thinkingLevel": "LOW", "includeThoughts": false]]]],
        ["match": ["model": "chat-base-2.5"],
         "modelConfig": ["generateContentConfig": ["thinkingConfig": ["thinkingBudget": 128, "includeThoughts": false]]]],
    ]

    static let geminiInitialize: [String: Any] = ["protocolVersion": 1, "clientCapabilities": [:] as [String: Any]]

    /// `session/new`: the call's folder, and Wortel's tool server as the only
    /// MCP server, its token in a header, as ACP carries them.
    static func geminiSession(folder: String, url: String, token: String?) -> [String: Any] {
        guard let token else { return ["cwd": folder, "mcpServers": [] as [Any]] }
        return ["cwd": folder, "mcpServers": [[
            "type": "http", "name": serverName, "url": url,
            "headers": [["name": "Authorization", "value": "Bearer \(token)"]],
        ] as [String: Any]]]
    }

    /// `session/prompt` for one turn.
    static func geminiPrompt(session: String, text: String) -> [String: Any] {
        ["sessionId": session, "prompt": [["type": "text", "text": text]]]
    }

    // MARK: Files

    /// `data` written to a new file at `url`, readable by the user alone
    /// (0600 from its creation, never wider for a moment), replacing
    /// whatever was there; a link there is removed, not followed.
    static func writePrivate(_ data: Data, to url: URL) throws {
        try? FileManager.default.removeItem(at: url)
        let descriptor = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(descriptor) }
        try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            guard let base = bytes.baseAddress else { return }
            var offset = 0
            while offset < bytes.count {
                let written = write(descriptor, base + offset, bytes.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
                offset += written
            }
        }
    }

    /// A pipe for a mind's stdin whose writing end raises no SIGPIPE: a
    /// write to a mind that has died fails with EPIPE instead, where it
    /// would have ended Wortel, which doesn't ignore the signal (review of
    /// 1d8df1b2).
    static func inputPipe() -> Pipe {
        let pipe = Pipe()
        _ = fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        return pipe
    }

    // MARK: Codex

    /// `codex app-server` and its settings for this run. The user's own
    /// config isn't read at all (`CODEX_HOME` is the call's, `codexHome`),
    /// so these are the whole of it: Wortel's tools, approved without
    /// asking (without it every call of one fails), only those tools, no
    /// shell, no web search, no plugins, apps, hooks, memories or skills.
    /// `apply_patch` and a few of Codex's own stay, held by the read-only
    /// sandbox and the `never` approval of the thread (`codexThread`).
    /// `features.code_mode_host` stays on: off, Wortel's tools vanished
    /// (2026-12-14).
    static func codex(url: String, tools: [String]) -> [String] {
        let list = tools.map { "\"\($0)\"" }.joined(separator: ",")
        let settings = [
            "mcp_servers.\(serverName).url=\"\(url)\"",
            "mcp_servers.\(serverName).bearer_token_env_var=\"\(tokenVariable)\"",
            "mcp_servers.\(serverName).default_tools_approval_mode=\"approve\"",
            "mcp_servers.\(serverName).enabled_tools=[\(list)]",
            "features.shell_tool=false",
            "features.unified_exec=false",
            "web_search=\"disabled\"",
            "features.apps=false",
            "features.plugins=false",
            "features.hooks=false",
            "features.memories=false",
            "features.goals=false",
            "features.image_generation=false",
            "features.browser_use=false",
            "features.computer_use=false",
            "features.in_app_browser=false",
            "features.multi_agent=false",
            "features.sleep_tool=false",
            "features.shell_snapshot=false",
            "skills.include_instructions=false",
        ]
        return ["app-server"] + settings.flatMap { ["-c", $0] }
    }

    /// The app-server's `initialize`.
    static let codexInitialize: [String: Any] = [
        "clientInfo": ["name": "wortel-voice", "version": "1"],
        "capabilities": [:] as [String: Any],
    ]

    /// The call's thread: kept in memory only, the system prompt as the
    /// developer's instructions, nothing it may write or run, and nothing
    /// to approve. `model` only when one is set.
    static func codexThread(system: String, folder: String, model: String?) -> [String: Any] {
        var params: [String: Any] = [
            "ephemeral": true,
            "cwd": folder,
            "sandbox": "read-only",
            "approvalPolicy": "never",
            "developerInstructions": system,
        ]
        if let model { params["model"] = model }
        return params
    }

    /// One turn of the call's thread, thinking as little as Claude Code's
    /// `--effort low`.
    static func codexTurn(thread: String, text: String) -> [String: Any] {
        ["threadId": thread, "input": [["type": "text", "text": text]], "effort": "low"]
    }

    /// The call's `CODEX_HOME` (`home`), from the user's (`user`): their
    /// `auth.json` linked, never copied, when it is their login
    /// (`codexUsesLoginFile`), with `auth.lock` beside it linked too, so a
    /// refresh here and one in their own Codex take the same lock; and a
    /// `config.toml` of their routing alone (`codexRouting`), readable by
    /// them alone. Read from Codex 0.174.0's code (`login/src/auth/
    /// storage_file.rs`, 2026-12-14): a refreshed login is written to a
    /// temporary file renamed over the link's target, not the link
    /// ("Symlinks retain their target"), so it lands in the user's file.
    static func makeCodexHome(_ home: URL, user: URL) throws -> CodexRouting {
        let manager = FileManager.default
        try manager.createDirectory(at: home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let config = VoiceMindEnvironment.readSettings(user.appendingPathComponent("config.toml"))
            .map { String(decoding: $0, as: UTF8.self) } ?? ""
        let routing = codexRouting(userConfig: config)
        let auth = user.appendingPathComponent("auth.json")
        if codexUsesLoginFile(routing), manager.fileExists(atPath: auth.path) {
            try manager.createSymbolicLink(at: home.appendingPathComponent("auth.json"), withDestinationURL: auth)
            try manager.createSymbolicLink(at: home.appendingPathComponent("auth.lock"),
                                           withDestinationURL: user.appendingPathComponent("auth.lock"))
        }
        try writePrivate(Data(routing.config.utf8), to: home.appendingPathComponent("config.toml"))
        return routing
    }

    /// Whether the user's Codex keeps its login in `auth.json`: its store
    /// is `file`, Codex's default. With `keyring` or `auto` the login is in
    /// the keychain, under a name made from the path of the user's own
    /// `CODEX_HOME`, which a call's home can't reach; an `auth.json` there
    /// may be an old one, and a refresh in a call would save the new login
    /// under the call's name, gone with the call, the user's own left with
    /// a used refresh token (Codex 0.174.0, `login/src/auth/storage.rs`,
    /// 2026-12-14). So a call's Codex always stores to a file.
    static func codexUsesLoginFile(_ routing: CodexRouting) -> Bool {
        !["keyring", "auto"].contains(routing.store ?? "file")
    }

    static let codexKeychainMessage = "Codex keeps its sign-in in the keychain, where a call can\u{2019}t use it."
    static let codexSignedOutMessage = "Codex isn\u{2019}t signed in."

    /// Why the user's Codex can't sign in for a call, or nil when it can:
    /// its provider needs no OpenAI login, a key is in `environment`, or
    /// its login is a file (`codexUsesLoginFile`) that is there.
    static func codexSignIn(routing: CodexRouting, hasLoginFile: Bool, environment: [String: String]) -> String? {
        guard routing.needsOpenAILogin else { return nil }
        if ["OPENAI_API_KEY", "CODEX_API_KEY"].contains(where: { !(environment[$0] ?? "").isEmpty }) { return nil }
        guard codexUsesLoginFile(routing) else { return codexKeychainMessage }
        return hasLoginFile ? nil : codexSignedOutMessage
    }

    /// How the user's Codex reaches its model, from their `config.toml`.
    struct CodexRouting: Equatable {
        /// The call's `config.toml`.
        var config: String
        /// The variables the providers read their keys from (`env_key`),
        /// which the environment must pass.
        var variables: [String]
        /// The user's `cli_auth_credentials_store`, `model` and provider,
        /// a profile's over the top level's.
        var store: String?
        var model: String?
        var provider: String?
        /// The provider signs in with OpenAI's login: OpenAI's own, or one
        /// of the user's that says `requires_openai_auth = true`.
        var needsOpenAILogin: Bool
    }

    /// The `config.toml` of the call's own `CODEX_HOME`: how the user's
    /// Codex reaches its model, taken from their `config.toml` and nothing
    /// else of it (their MCP servers, plugins, hooks and projects stay
    /// out). The top-level `model` (so "Codex's default" is theirs),
    /// `model_provider`, `profile` and the few keys that pick an account
    /// or a base URL; every `[model_providers.…]` table whole; and of each
    /// `[profiles.…]`, its model, provider and base URL alone (a profile's
    /// own `features` would turn back on what the call turns off). The
    /// store is always `file` (`codexUsesLoginFile`). Read statement by
    /// statement (`tomlStatements`), so a multi-line string or array is
    /// taken whole or left out whole, and a line inside one that looks
    /// like a table never starts one (the review of 1d8df1b2).
    static func codexRouting(userConfig: String) -> CodexRouting {
        var top: [String] = []
        var tables: [String] = []
        var variables: [String] = []
        var values: [String: String] = [:]
        var profiles: [String: [String: String]] = [:]
        var providers: [String: [String: String]] = [:]
        var section: [String]?
        var header: [String] = []
        var headed: Set<[String]> = []
        for statement in tomlStatements(userConfig) {
            switch statement.kind {
            case .other:
                continue
            case .table(let path):
                section = path
                header = statement.lines
                if path.first == "model_providers" {
                    if tables.last.map({ !$0.isEmpty }) == true { tables.append("") }
                    tables += statement.lines
                }
            case .blank:
                if section?.first == "model_providers" { tables += statement.lines }
            case .pair(let key):
                let value = simpleValue(statement.value)
                guard let path = section else {
                    if key == "cli_auth_credentials_store" { values[key] = value }
                    if codexRoutingKeys.contains(key) {
                        top += statement.lines
                        values[key] = value
                    }
                    continue
                }
                if path.first == "model_providers" {
                    tables += statement.lines
                    if key == "env_key", let value { variables.append(value) }
                    if path.count == 2, let value { providers[path[1], default: [:]][key] = value }
                } else if path.first == "profiles", path.count == 2, codexProfileKeys.contains(key) {
                    if headed.insert(path).inserted {
                        if tables.last.map({ !$0.isEmpty }) == true { tables.append("") }
                        tables += header
                    }
                    tables += statement.lines
                    if let value { profiles[path[1], default: [:]][key] = value }
                }
            }
        }
        while tables.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { tables.removeLast() }
        let lines = ["cli_auth_credentials_store = \"file\""] + top + (tables.isEmpty ? [] : [""] + tables)
        let profile = values["profile"].flatMap { profiles[$0] }
        let provider = profile?["model_provider"] ?? values["model_provider"]
        let needsLogin = provider.map { $0 == "openai" || providers[$0]?["requires_openai_auth"] == "true" } ?? true
        return CodexRouting(config: lines.joined(separator: "\n") + "\n", variables: variables,
                            store: values["cli_auth_credentials_store"], model: profile?["model"] ?? values["model"],
                            provider: provider, needsOpenAILogin: needsLogin)
    }

    private static let codexRoutingKeys: Set<String> = [
        "model", "model_provider", "profile", "openai_base_url", "chatgpt_base_url",
        "forced_login_method", "forced_chatgpt_workspace_id",
    ]

    private static let codexProfileKeys: Set<String> = ["model", "model_provider", "chatgpt_base_url"]

    /// A quoted string (with no escape in it) or a bare word, number or
    /// boolean, without a comment after it, unquoted: never an array, an
    /// inline table or a multi-line string. Nil for anything else.
    private static func simpleValue(_ text: String) -> String? {
        let value = text.trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("\"\"\"") || value.hasPrefix("'''") { return nil }
        if let quote = value.first, quote == "\"" || quote == "'" {
            let rest = value.dropFirst()
            guard let close = rest.firstIndex(of: quote) else { return nil }
            let inner = rest[..<close]
            if quote == "\"" && inner.contains("\\") { return nil }
            let after = rest[rest.index(after: close)...].trimmingCharacters(in: .whitespaces)
            guard after.isEmpty || after.hasPrefix("#") else { return nil }
            return String(inner)
        }
        let bare = value.split(separator: "#", maxSplits: 1).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        guard !bare.isEmpty, bare.allSatisfy({ $0.isLetter || $0.isNumber || "-_.".contains($0) }) else { return nil }
        return bare
    }

    // MARK: TOML, as far as the routing needs

    /// One statement of a TOML file: a blank or comment line, a table's
    /// header (its path), a key and its value (all its lines, a multi-line
    /// string or array whole), or a line that is none of those.
    struct TOMLStatement {
        enum Kind: Equatable {
            case blank, other
            case table([String])
            case pair(String)
        }
        let kind: Kind
        var lines: [String]
        /// A pair's value: the text after `=`, through its last line.
        var value: String
    }

    /// `text` as statements. A value left open at the end (a string or an
    /// array never closed) is left out.
    static func tomlStatements(_ text: String) -> [TOMLStatement] {
        var statements: [TOMLStatement] = []
        var scan = TOMLScan()
        var open: TOMLStatement?
        for raw in text.components(separatedBy: "\n") {
            let line = raw.hasSuffix("\r") ? String(raw.dropLast()) : raw
            if var statement = open {
                statement.lines.append(line)
                statement.value += "\n" + line
                scan.read(line)
                if scan.isClosed {
                    statements.append(statement)
                    open = nil
                } else {
                    open = statement
                }
                continue
            }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") {
                statements.append(TOMLStatement(kind: .blank, lines: [line], value: ""))
            } else if trimmed.hasPrefix("[") {
                statements.append(TOMLStatement(kind: tablePath(trimmed).map { .table($0) } ?? .other, lines: [line], value: ""))
            } else if let equals = keyEnd(trimmed) {
                let value = String(trimmed[trimmed.index(after: equals)...])
                let statement = TOMLStatement(kind: .pair(key(trimmed[..<equals])), lines: [line], value: value)
                scan = TOMLScan()
                scan.read(value)
                if scan.isClosed { statements.append(statement) } else { open = statement }
            } else {
                statements.append(TOMLStatement(kind: .other, lines: [line], value: ""))
            }
        }
        return statements
    }

    /// Where a value stands as its lines are read: in a multi-line string,
    /// or inside brackets or braces.
    private struct TOMLScan {
        private var inBasic = false
        private var inLiteral = false
        private var depth = 0
        var isClosed: Bool { !inBasic && !inLiteral && depth <= 0 }

        mutating func read(_ line: String) {
            let characters = Array(line)
            var index = 0
            func starts(_ delimiter: Character) -> Bool {
                index + 2 < characters.count && characters[index] == delimiter
                    && characters[index + 1] == delimiter && characters[index + 2] == delimiter
            }
            while index < characters.count {
                let character = characters[index]
                if inBasic || inLiteral {
                    if inBasic, character == "\\" { index += 2; continue }
                    let delimiter: Character = inBasic ? "\"" : "'"
                    if starts(delimiter) {
                        inBasic = false
                        inLiteral = false
                        index += 3
                        while index < characters.count, characters[index] == delimiter { index += 1 }
                    } else {
                        index += 1
                    }
                    continue
                }
                switch character {
                case "#":
                    return
                case "\"", "'":
                    if starts(character) {
                        if character == "\"" { inBasic = true } else { inLiteral = true }
                        index += 3
                        continue
                    }
                    index += 1
                    while index < characters.count, characters[index] != character {
                        index += character == "\"" && characters[index] == "\\" ? 2 : 1
                    }
                    index += 1
                case "[", "{":
                    depth += 1
                    index += 1
                case "]", "}":
                    depth -= 1
                    index += 1
                default:
                    index += 1
                }
            }
        }
    }

    /// Where a key ends: the first `=` outside quotes.
    private static func keyEnd(_ line: String) -> String.Index? {
        var quote: Character?
        var index = line.startIndex
        while index < line.endIndex {
            let character = line[index]
            if let open = quote {
                if character == open { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == "=" {
                return index
            }
            index = line.index(after: index)
        }
        return nil
    }

    /// A key as written, its quotes taken off when it is one quoted name;
    /// a dotted key stays dotted, and so matches no plain name.
    private static func key(_ text: Substring) -> String {
        let key = text.trimmingCharacters(in: .whitespaces)
        if key.count >= 2, let first = key.first, first == "\"" || first == "'", key.last == first,
           !key.dropFirst().dropLast().contains(first) {
            return String(key.dropFirst().dropLast())
        }
        return key
    }

    /// A table header's path, its parts unquoted: `[model_providers."a b"]`
    /// is ["model_providers", "a b"]. Nil when it doesn't read as one.
    private static func tablePath(_ line: String) -> [String]? {
        var text = Substring(line)
        let double = text.hasPrefix("[[")
        text = text.dropFirst(double ? 2 : 1)
        var parts: [String] = []
        var part = ""
        var quote: Character?
        for character in text {
            if let open = quote {
                if character == open { quote = nil } else { part.append(character) }
                continue
            }
            switch character {
            case "\"", "'":
                quote = character
            case ".":
                parts.append(part.trimmingCharacters(in: .whitespaces))
                part = ""
            case "]":
                parts.append(part.trimmingCharacters(in: .whitespaces))
                return parts.contains(where: \.isEmpty) ? nil : parts
            default:
                part.append(character)
            }
        }
        return nil
    }
}
