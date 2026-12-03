import Foundation

/// The orchestra's rules, apart from the app so they can be tested: who may
/// start a player, what the player is told, what its conductor is told, and
/// when. An experiment; the plan and every decision behind these numbers is
/// `macos/docs/orchestra-plan.md`.
///
/// A **conductor** is a session that ran `wortel spawn`. A **player** is a
/// session it started that way. A **relay** is what Wortel types into the
/// conductor when a player's turn ends.
enum Orchestra {
    /// Open players one conductor may have. The next `spawn` is refused.
    static let maxPlayers = 8
    /// How much of a player's answer a relay carries. The rest is a
    /// `wortel read --answer` away.
    static let relayAnswerLimit = 4_000
    /// Relays typed one after another with no key from the person in the
    /// conductor, after which they are held and the conductor raises a dot:
    /// two agents can keep each other busy for ever, and nobody would see.
    static let brakeAfter = 30
    /// How long relays wait behind what the person may have half typed in
    /// the conductor before it raises a dot about them.
    /// `WORTEL_RELAY_DRAFT_AFTER` shortens it for a test.
    static var draftPatience: TimeInterval {
        ProcessInfo.processInfo.environment["WORTEL_RELAY_DRAFT_AFTER"].flatMap(TimeInterval.init) ?? 600
    }

    // MARK: - Who may play

    /// The agents a player can be: those that report their state (so a turn
    /// end is known) and take a first prompt on their command line, with how
    /// they take it.
    static let playable: [String: PromptStyle] = [
        "claude": .argument,
        "codex": .argument,
        "pi": .argument,
        "opencode": .option("--prompt"),
    ]

    enum PromptStyle: Equatable {
        /// The prompt is the last word: `claude "…"`.
        case argument
        /// The prompt follows an option: `opencode --prompt "…"`.
        case option(String)
    }

    /// Why a `spawn` can't go ahead, in words for the agent that asked.
    enum Refusal: Equatable {
        /// A player may not start players of its own: one level.
        case fromPlayer
        case full
        /// The caller has no agent running, or one that doesn't report.
        case conductorSilent(agent: String?)
        case cannotPlay(agent: String)
        /// The agent takes no model or effort on its command line.
        case cannotTune(agent: String)
        case unknownEffort(agent: String, effort: String)
        /// A model or effort that isn't one plain word, which the line that
        /// starts the player could not carry safely.
        case unsafeValue(String)

        var message: String {
            switch self {
            case .fromPlayer:
                return "A player can't start players of its own. Say what you need in your answer, and your conductor can start one."
            case .full:
                return "This session already has \(Orchestra.maxPlayers) open players. Close one that is done first (wortel close --session <player>)."
            case .conductorSilent(let agent?):
                return "\(agent) doesn't report when its turns end, so it can't conduct: nothing could tell it when a player is done."
            case .conductorSilent(nil):
                return "spawn is for an agent to run: no agent is running in this session."
            case .cannotPlay(let agent):
                let names = Orchestra.playable.keys.sorted().joined(separator: ", ")
                return "\(agent) can't be a player: Wortel can start \(names) with a task, and hear when their turns end."
            case .cannotTune(let agent):
                return "\(agent) can't be started with a model or an effort: it uses the ones chosen in \(agent) itself. "
                    + "Leave out --model and --effort."
            case .unknownEffort(let agent, let effort):
                let known = (Orchestra.efforts[agent] ?? []).joined(separator: ", ")
                return "\(agent) has no effort called \(effort). It takes \(known)."
            case .unsafeValue(let value):
                return "\u{201c}\(value)\u{201d} isn't a model or effort name Wortel can pass on: one word of letters, "
                    + "digits and . _ - / : @"
            }
        }
    }

    /// Whether a session may start a player of `agent` now, with `tuning`
    /// as asked for.
    static func refusal(callerIsPlayer: Bool, openPlayers: Int, conductorAgent: String?,
                        conductorReports: Bool, agent: String?, tuning: Tuning = Tuning()) -> Refusal? {
        if callerIsPlayer { return .fromPlayer }
        guard let conductorAgent, conductorReports else { return .conductorSilent(agent: conductorAgent) }
        let agent = agent ?? conductorAgent
        guard playable[agent] != nil else { return .cannotPlay(agent: agent) }
        for value in [tuning.model, tuning.effort].compactMap({ $0 }) where !AgentCommandLine.isPlain(value) {
            return .unsafeValue(value)
        }
        if !tuning.isEmpty, tuningWords(agent: agent, tuning: tuning) == nil { return .cannotTune(agent: agent) }
        if let effort = tuning.effort, let known = efforts[agent], !known.contains(effort) {
            return .unknownEffort(agent: agent, effort: effort)
        }
        if openPlayers >= maxPlayers { return .full }
        return nil
    }

    // MARK: - Model and effort

    /// The model an agent runs and how hard it thinks: as asked for with
    /// `spawn --model --effort`, as read from the agent's own files, or as
    /// typed on its command line. Agent-specific names, passed on as they
    /// are: Wortel keeps no list of models.
    struct Tuning: Equatable, Sendable, Codable {
        var model: String?
        var effort: String?

        var isEmpty: Bool { model == nil && effort == nil }

        /// `other`'s values where this has none.
        func over(_ other: Tuning) -> Tuning {
            Tuning(model: model ?? other.model, effort: effort ?? other.effort)
        }

        /// Only the values `agent`'s start line can carry: one plain word
        /// each, and an effort it is known to take. A value read from a file
        /// that isn't is left to the agent's default, rather than refusing
        /// the player.
        func passable(for agent: String) -> Tuning {
            Tuning(model: model.flatMap { AgentCommandLine.isPlain($0) ? $0 : nil },
                   effort: effort.flatMap {
                       AgentCommandLine.isPlain($0) && Orchestra.efforts[agent]?.contains($0) == true ? $0 : nil
                   })
        }
    }

    /// The efforts each agent takes, from its own `--help`: Claude Code's
    /// `--effort`, Codex's `model_reasoning_effort`, Pi's `--thinking`.
    static let efforts: [String: [String]] = [
        "claude": ["low", "medium", "high", "xhigh", "max"],
        "codex": ["none", "minimal", "low", "medium", "high", "xhigh"],
        "pi": ["off", "minimal", "low", "medium", "high", "xhigh", "max"],
    ]

    /// The words that start `agent` with `tuning`, or nil when it takes no
    /// such words (OpenCode 2 chooses its model in its own interface).
    static func tuningWords(agent: String, tuning: Tuning) -> [String]? {
        var words: [String] = []
        switch agent {
        case "claude":
            if let model = tuning.model { words += ["--model", model] }
            if let effort = tuning.effort { words += ["--effort", effort] }
        case "codex":
            if let model = tuning.model { words += ["-m", model] }
            if let effort = tuning.effort { words += ["-c", "model_reasoning_effort=\(effort)"] }
        case "pi":
            if let model = tuning.model { words += ["--model", model] }
            if let effort = tuning.effort { words += ["--thinking", effort] }
        default:
            return tuning.isEmpty ? [] : nil
        }
        return words
    }

    /// The flags that set an agent's model and its effort: options, and
    /// keys of Codex's `-c key=value`.
    private static let modelFlags: [String: (options: Set<String>, keys: Set<String>)] = [
        "claude": (["--model"], []),
        "codex": (["--model", "-m"], ["model"]),
        // A provider of its own would contradict a model given as `provider/id`.
        "pi": (["--model", "--provider"], []),
    ]
    private static let effortFlags: [String: (options: Set<String>, keys: Set<String>)] = [
        "claude": (["--effort"], []),
        "codex": ([], ["model_reasoning_effort"]),
        "pi": (["--thinking"], []),
    ]
    private static let configOptions: Set<String> = ["-c", "--config"]

    /// `words` (flags carried from the conductor's line) without the ones
    /// that set the model, or the effort, so new ones can take their place.
    static func withoutTuning(_ words: [String], agent: String, model: Bool, effort: Bool) -> [String] {
        var options: Set<String> = [], keys: Set<String> = []
        if model, let flags = modelFlags[agent] { options.formUnion(flags.options); keys.formUnion(flags.keys) }
        if effort, let flags = effortFlags[agent] { options.formUnion(flags.options); keys.formUnion(flags.keys) }
        var kept: [String] = []
        var index = 0
        while index < words.count {
            let word = words[index]
            let (name, attached) = split(word)
            let width = attached == nil && index + 1 < words.count ? 2 : 1
            if options.contains(name) {
                index += width
                continue
            }
            if configOptions.contains(name) {
                let value = attached ?? (index + 1 < words.count ? words[index + 1] : "")
                if keys.contains(String(value.prefix { $0 != "=" })) {
                    index += width
                    continue
                }
            }
            kept.append(word)
            index += 1
        }
        return kept
    }

    /// What `argv`, an agent's command line, sets its model and effort to.
    static func tuning(agent: String, argv: String?) -> Tuning {
        let words = AgentCommandLine.carriedFlags(agent: agent, argv: argv)
        func value(_ flags: (options: Set<String>, keys: Set<String>)?) -> String? {
            guard let flags else { return nil }
            var found: String?
            var index = 0
            while index < words.count {
                let (name, attached) = split(words[index])
                let next = attached ?? (index + 1 < words.count ? words[index + 1] : nil)
                // A value follows only the flags looked for here; any other
                // word, a flag of another kind or its value, is stepped over
                // alone (a carried value never starts with a dash).
                var takesValue = false
                if flags.options.contains(name) {
                    takesValue = true
                    if name != "--provider" { found = next }
                } else if configOptions.contains(name), let next {
                    takesValue = true
                    let (key, rest) = (String(next.prefix { $0 != "=" }), next.drop { $0 != "=" }.dropFirst())
                    if flags.keys.contains(key) {
                        found = String(rest).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                    }
                }
                index += takesValue && attached == nil ? 2 : 1
            }
            return found
        }
        return Tuning(model: value(modelFlags[agent]), effort: value(effortFlags[agent]))
    }

    private static func split(_ word: String) -> (name: String, value: String?) {
        guard word.hasPrefix("-"), let equals = word.firstIndex(of: "=") else { return (word, nil) }
        return (String(word[..<equals]), String(word[word.index(after: equals)...]))
    }

    // MARK: - What a player is told

    /// The task, and the paragraph every player is given with it. Plain
    /// words, and no dashes: an agent copies what it is shown.
    static func brief(task: String) -> String {
        """
        You are a player in an orchestra in Wortel. Another agent session, your conductor, started \
        you with the task below and will read your final answer. Work only in this directory, on this \
        branch. When the work is done, commit it here. Do not merge, push, or close this session. End \
        your turn with what you changed, how you checked it, and anything still open. If you need a \
        decision, ask it in plain words and end your turn: your conductor will answer.

        Task:
        \(task)
        """
    }

    /// The line a player's shell is given: the agent started as its
    /// conductor's was (the words that launch it and the flags that set how
    /// it runs, `AgentCommandLine`) when it is the same agent, else by its
    /// bare name, then its first prompt read from the brief's file.
    ///
    /// The brief goes through a file because a typed line holds at most 1024
    /// bytes (`WortelCommandParser.typedLineLimit`), and a brief is longer.
    /// `"$(cat '…')"` reads the same in zsh, bash and fish, and the path is
    /// Wortel's own, with no quote in it.
    ///
    /// `tuning` replaces the model and effort the conductor's line carried:
    /// one asked for, or the ones the conductor is running now (changed
    /// with `/model` since it started, say).
    static func startLine(agent: String, conductorAgent: String?, conductorArgv: String?,
                          briefPath: String, tuning: Tuning = Tuning()) -> String? {
        guard let style = playable[agent], !briefPath.contains("'"),
              let tuned = tuningWords(agent: agent, tuning: tuning) else { return nil }
        var words: [String]
        if agent == conductorAgent {
            words = (AgentCommandLine.launcher(agent: agent, argv: conductorArgv) ?? [agent])
                + withoutTuning(AgentCommandLine.carriedFlags(agent: agent, argv: conductorArgv), agent: agent,
                                model: tuning.model != nil, effort: tuning.effort != nil)
        } else {
            words = [agent]
        }
        words += tuned
        let prompt = "\"$(cat '\(briefPath)')\""
        switch style {
        case .argument: words.append(prompt)
        case .option(let option): words += [option, prompt]
        }
        return words.joined(separator: " ") + "\n"
    }

    // MARK: - What a conductor is told

    /// One player's turn, owed to its conductor until it is typed there.
    /// Saved with the player, so a quit doesn't lose it.
    struct Relay: Codable, Equatable {
        enum Outcome: String, Codable {
            case finished
            case failed
        }
        var outcome: Outcome
        /// The answer whole, cut at `relayAnswerLimit`, or nil when there was
        /// none to read (an agent whose files aren't known, a turn that ended
        /// in a tool call).
        var answer: String?
        /// The person typed into the player since its last relay: what it
        /// did, it may have done for them.
        var personSpoke: Bool
        var at: Date
    }

    /// Who a relay is from, as the message names it.
    struct From: Equatable {
        var name: String
        var id: String
        var branch: String?
        /// What its branch holds that the conductor's doesn't, read from git
        /// as the relay is typed. nil for a player working in the
        /// conductor's own directory, or when git couldn't say.
        var work: Work? = nil
    }

    /// A player's branch measured against its conductor's `HEAD`: what the
    /// player did, which its answer only says it did.
    struct Work: Equatable {
        /// Commits on the player's branch and not on the conductor's.
        var commits: Int
        /// The first lines of the newest of them, newest first, at most
        /// `workSubjects`.
        var subjects: [String]
        /// `git diff --shortstat` from where they parted: "3 files changed,
        /// 40 insertions(+), 12 deletions(-)". nil when nothing differs.
        var changed: String?
        /// Files changed and not committed in the player's worktree.
        var uncommitted: Int
    }

    static let workSubjects = 3

    /// One line: the commits, what they change, and what is left
    /// uncommitted, which the brief asked it to commit.
    static func line(_ work: Work) -> String {
        var line: String
        if work.commits == 0 {
            line = "Nothing committed on its branch yet."
        } else {
            let count = work.commits == 1 ? "1 commit" : "\(work.commits) commits"
            let shown = work.subjects.prefix(workSubjects).map { "\u{201c}\($0)\u{201d}" }
            let more = work.commits > shown.count ? ", \u{2026}" : ""
            line = "Its branch: \(count) on top of yours (\(shown.joined(separator: ", "))\(more))"
            if let changed = work.changed { line += ", " + changed }
            line += "."
        }
        if work.uncommitted > 0 {
            line += work.uncommitted == 1 ? " 1 file not committed." : " \(work.uncommitted) files not committed."
        }
        return line
    }

    /// The text typed into the conductor for everything owed to it: a line
    /// that says who is speaking, then each player's turn. Made to be read
    /// cold, by a conductor that may have cleared its conversation since.
    static func message(_ relays: [(from: From, relay: Relay)]) -> String {
        var parts = ["[From your players, through Wortel. Not from the person.]"]
        for (from, relay) in relays {
            let short = String(from.id.prefix(8))
            var head = "\u{201c}\(from.name)\u{201d} (\(short)) \(relay.outcome == .failed ? "failed" : "finished")."
            if let branch = from.branch { head += " Branch \(branch)." }
            if relay.personSpoke { head += " The person spoke to this player since its last relay." }
            var part = head
            if let work = from.work { part += "\n" + line(work) }
            if let answer = relay.answer {
                part += "\n" + AgentAnswer.clipped(answer, to: relayAnswerLimit)
                part += "\nWhole answer: wortel read \(short) --answer"
            } else {
                part += "\nIts answer couldn't be read. Its screen: wortel read \(short) --lines 80"
            }
            parts.append(part)
        }
        return parts.joined(separator: "\n\n")
    }
}

/// Whether owed relays may be typed into their conductor now. Pure: the
/// manager gathers what it knows and carries out the answer.
enum RelayDelivery {
    struct Inputs: Equatable {
        /// An agent is running in the conductor, or asleep there.
        var agentPresent: Bool
        /// It was there at launch and is still being brought back: the
        /// relays wait for it rather than being dropped.
        var comingBack: Bool
        var asleep: Bool
        /// It says what it is doing (`SessionManager.reports`).
        var reports: Bool
        var working: Bool
        /// Blocked on the person, or with a "needs input" standing.
        var asking: Bool
        /// The person typed in it since their last Return: there may be a
        /// draft in its box that a paste and a Return would send.
        var draft: Bool
        /// Relays typed in a row with no key from the person.
        var inARow: Int
    }

    enum Decision: Equatable {
        case deliver
        case wake
        /// Not now; asked again when something changes.
        case wait(Reason)
        /// No agent to tell: the relays go, and the players speak to the
        /// person as any session does.
        case drop
    }

    enum Reason: String, Equatable {
        case working
        case asking
        case draft
        case starting
        case brake
    }

    static func decide(_ inputs: Inputs) -> Decision {
        guard inputs.agentPresent else { return inputs.comingBack ? .wait(.starting) : .drop }
        if inputs.asleep { return .wake }
        if inputs.inARow >= Orchestra.brakeAfter { return .wait(.brake) }
        if inputs.asking { return .wait(.asking) }
        if inputs.working { return .wait(.working) }
        // An agent that has stopped saying what it does (an older version, a
        // restart) is starting, or isn't one to type a relay into.
        if !inputs.reports { return .wait(.starting) }
        if inputs.draft { return .wait(.draft) }
        return .deliver
    }
}

/// The model and effort an agent is running, read from the file it keeps
/// its conversation in: what it runs now, after a `/model` or a change of
/// effort in its own interface, which its command line no longer says.
/// The newest record wins. Checked against real files on 2026-12-03.
extension Orchestra.Tuning {
    /// Claude Code: `message.model` on each answer, and `effort` beside it.
    /// An answer it made up itself (`<synthetic>`, an error) names no model.
    static func claude(_ data: Data) -> Self? {
        for object in newestFirst(data) where object["type"] as? String == "assistant" {
            guard let message = object["message"] as? [String: Any], let model = message["model"] as? String,
                  !model.hasPrefix("<") else { continue }
            return Self(model: model, effort: object["effort"] as? String)
        }
        return nil
    }

    /// Codex: a `turn_context` at every turn, with `model` and `effort`, or
    /// both in its collaboration mode's settings. No effort is the model's
    /// default.
    static func codex(_ data: Data) -> Self? {
        for object in newestFirst(data) where object["type"] as? String == "turn_context" {
            guard let payload = object["payload"] as? [String: Any] else { continue }
            let settings = (payload["collaboration_mode"] as? [String: Any])?["settings"] as? [String: Any]
            let model = payload["model"] as? String ?? settings?["model"] as? String
            let effort = payload["effort"] as? String ?? settings?["reasoning_effort"] as? String
            guard model != nil || effort != nil else { continue }
            return Self(model: model, effort: effort)
        }
        return nil
    }

    /// Pi: a `model_change` and a `thinking_level_change` whenever either is
    /// set, the first ones at the top of the file; its answers name their
    /// model too. A model is `provider/id`, which `pi --model` takes back.
    static func pi(_ data: Data) -> Self? {
        var model: String?, effort: String?
        func named(_ provider: Any?, _ id: String) -> String {
            (provider as? String).map { "\($0)/\(id)" } ?? id
        }
        for object in newestFirst(data) {
            switch object["type"] as? String {
            case "model_change" where model == nil:
                if let id = object["modelId"] as? String { model = named(object["provider"], id) }
            case "thinking_level_change" where effort == nil:
                effort = object["thinkingLevel"] as? String
            case "message" where model == nil:
                if let message = object["message"] as? [String: Any], message["role"] as? String == "assistant",
                   let id = message["model"] as? String {
                    model = named(message["provider"], id)
                }
            default:
                break
            }
            if model != nil, effort != nil { break }
        }
        return model == nil && effort == nil ? nil : Self(model: model, effort: effort)
    }

    /// JSON lines, last first, read only as far as needed.
    private static func newestFirst(_ data: Data) -> some Sequence<[String: Any]> {
        data.split(separator: 0x0A).reversed().lazy.compactMap {
            (try? JSONSerialization.jsonObject(with: Data($0))) as? [String: Any]
        }
    }
}
