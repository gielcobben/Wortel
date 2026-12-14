import Foundation

/// The agent a voice call's mind runs on: Claude Code, Pi or Codex, each
/// headless, with Wortel's tools and nothing of the user's work set up
/// (`VoiceMind`, `docs/voice-call.md`, "The mind runs on the session's
/// agent"). Foundation only, so `VoiceMindEngineTests` can hold it: which
/// one a call takes, the models Settings offers for each, and the command
/// line and first messages each is started with.
///
/// Asked for 2026-12-14: a call ran on `claude -p` alone, so a Pi user with
/// no Claude Code couldn't call. "It should all default and work the same":
/// one rule for which engine, one rule for the model, one Model row.
enum VoiceMindEngine: String, CaseIterable, Sendable {
    // The agent's command, as `Session.runningAgent` names it.
    case claude, pi, codex

    /// Tried in this order when the session's own agent can't be the mind
    /// (another agent, none, or one not installed here).
    static let order: [VoiceMindEngine] = [.claude, .pi, .codex]

    var name: String {
        switch self {
        case .claude: "Claude Code"
        case .pi: "Pi"
        case .codex: "Codex"
        }
    }

    var command: String { rawValue }

    /// The oldest version that can be a mind, nil for any. Pi before 1.10
    /// has no built-in MCP (`-e builtin:mcp`), so no way to reach Wortel's
    /// tools; Codex is held to the version the app-server's protocol was
    /// read from and tried with (0.174.0, 2026-12-14).
    var minimumVersion: [Int]? {
        switch self {
        case .claude: nil
        case .pi: [1, 10, 0]
        case .codex: [0, 174, 0]
        }
    }

    /// The engine a call on a session running `agent` thinks with: that
    /// agent when it can be a mind here, else the first in `order` that can.
    /// Nil when none can: the call doesn't start (`noneMessage`).
    static func choose(agent: String?, canRun: (VoiceMindEngine) -> Bool) -> VoiceMindEngine? {
        if let agent, let own = VoiceMindEngine(rawValue: agent), canRun(own) { return own }
        return order.first(where: canRun)
    }

    /// What the card says when no engine can run.
    static let noneMessage = "A call needs Claude Code, Pi or Codex installed. Install one, then call again."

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

    /// One line of the Model menu: a group's heading, or a choice, which
    /// sets `id` for `engine` (nil: the agent's default).
    struct Entry: Equatable {
        enum Kind: Equatable { case header, choice }
        let kind: Kind
        let title: String
        var engine: VoiceMindEngine?
        var id: String?
        var isOn = false
    }

    /// The Model menu: a group for each engine that can run here, in
    /// `VoiceMindEngine.order`, headed by its name, its default first and
    /// then its models. A stored model its list doesn't have (an id from
    /// before, a Pi model since removed, a list that couldn't be read) is
    /// still there, checked, so the menu shows what a call will use.
    static func menu(engines: [VoiceMindEngine], lists: [VoiceMindEngine: [VoiceMindModel]],
                     stored: [VoiceMindEngine: String]) -> [[Entry]] {
        VoiceMindEngine.order.filter(engines.contains).map { engine in
            let chosen = stored[engine]
            var models = engine == .claude ? claude : lists[engine] ?? []
            if let chosen, !models.contains(where: { $0.id == chosen }) {
                models.append(VoiceMindModel(id: chosen, name: name(of: chosen, engine: engine)))
            }
            var group = [Entry(kind: .header, title: engine.name, engine: engine)]
            group.append(Entry(kind: .choice, title: defaultName(engine), engine: engine, id: nil, isOn: chosen == nil))
            group += models.map { Entry(kind: .choice, title: $0.name, engine: engine, id: $0.id, isOn: $0.id == chosen) }
            return group
        }
    }

    /// What the Model row's pop-up shows: "Each agent's default" while no
    /// engine has a model set, the one model set (and its agent), or "Set
    /// per agent" for more than one.
    static func summary(engines: [VoiceMindEngine], stored: [VoiceMindEngine: String]) -> String {
        let set = VoiceMindEngine.order.filter { engines.contains($0) && stored[$0] != nil }
        guard let only = set.first else { return "Each agent\u{2019}s default" }
        guard set.count == 1, let id = stored[only] else { return "Set per agent" }
        return "\(name(of: id, engine: only)) in \(only.name)"
    }

    /// How the ready line names the mind: "Sonnet, through Claude Code", or
    /// "Pi's default model" when none is set.
    static func describe(engine: VoiceMindEngine, model: String?) -> String {
        guard let model else { return "\(engine.name)\u{2019}s default model" }
        return "\(name(of: model, engine: engine)), through \(engine.name)"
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
    /// `ps` shows it.
    static let urlVariable = "WORTEL_VOICE_MCP_URL"
    static let tokenVariable = "WORTEL_VOICE_MCP_TOKEN"

    /// `claude -p`, streaming both ways, as the call has always run it
    /// (`VoiceBrain`'s measurements): `--model` only when one is set, else
    /// Claude Code's own default (until 2026-12-14 Wortel passed Sonnet).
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

    static let serverName = "wortel"

    /// `pi --mode rpc`: one process for the call, a JSON command a line on
    /// stdin and its events on stdout. Only Wortel's tools (`--tools
    /// mcp__wortel__*`, which also leaves out the tools of servers in the
    /// user's own `mcp.json`), served through Pi's built-in MCP, which the
    /// extension file (`piExtension`) points at the tool server. No
    /// extension, skill, prompt template, theme or context file of the
    /// user's or a project's, no session saved, no network at startup
    /// beyond the model's own requests. Never `-p`: print mode waits for
    /// ever on an inherited stdin pipe (measured 2026-12-14, Pi 1.10.0).
    static func pi(system: String, extensionPath: String, model: String?) -> [String] {
        var arguments = [
            "--mode", "rpc",
            "--no-session",
            "--offline",
            "--no-extensions", "-e", "builtin:mcp", "-e", extensionPath,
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

    /// The extension Pi loads: Wortel's tool server, its tools declared to
    /// the model as Pi's own are (`direct`: otherwise they hide behind
    /// Pi's codemode tool), its URL and token read from the environment.
    static let piExtension = """
        // Written by Wortel for a voice call's mind, and removed when the call ends.
        export default function (pi: any) {
          pi.registerMcpServer("\(serverName)", {
            url: process.env.\(urlVariable),
            headers: { Authorization: `Bearer ${process.env.\(tokenVariable)}` },
            exposure: "direct",
          });
        }

        """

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

    /// The `config.toml` of the call's own `CODEX_HOME`: how the user's
    /// Codex reaches its model, taken from their `config.toml` and nothing
    /// else of it (their MCP servers, plugins, hooks and projects stay
    /// out). The top-level `model` (so "Codex's default" is theirs),
    /// `model_provider` and the few keys that pick an account or a base
    /// URL, each only as a one-line value, and every `[model_providers.…]`
    /// table whole. Also the names of the variables those providers read
    /// their keys from (`env_key`), which the environment must pass.
    static func codexRouting(userConfig: String) -> (config: String, variables: [String]) {
        // Top-level keys go before any table, or TOML would read them as
        // the table's.
        var top: [String] = []
        var tables: [String] = []
        var variables: [String] = []
        var inTable = false
        var inProvider = false
        for raw in userConfig.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                inTable = true
                inProvider = line.hasPrefix("[model_providers.") || line == "[model_providers]"
                if inProvider { tables.append(raw) }
                continue
            }
            if inProvider {
                tables.append(raw)
                if let value = assignment(line, key: "env_key") { variables.append(value) }
                continue
            }
            guard !inTable, let equals = line.firstIndex(of: "=") else { continue }
            let key = line[..<equals].trimmingCharacters(in: .whitespaces)
            guard codexRoutingKeys.contains(key) else { continue }
            guard let value = oneLineValue(line[line.index(after: equals)...]) else { continue }
            top.append("\(key) = \(value)")
        }
        while tables.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { tables.removeLast() }
        let config = (top + (tables.isEmpty ? [] : [""] + tables)).joined(separator: "\n")
        return (config.isEmpty ? "" : config + "\n", variables)
    }

    private static let codexRoutingKeys: Set<String> = [
        "model", "model_provider", "openai_base_url", "chatgpt_base_url",
        "forced_login_method", "forced_chatgpt_workspace_id", "cli_auth_credentials_store",
    ]

    /// A quoted string (with no escape in it) or a bare word, number or
    /// boolean, without a comment after it: never an array, an inline table
    /// or a multi-line string. Nil for anything else.
    private static func oneLineValue(_ text: Substring) -> String? {
        let value = text.trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("\"\"\"") || value.hasPrefix("'''") { return nil }
        if let quote = value.first, quote == "\"" || quote == "'" {
            let rest = value.dropFirst()
            guard let close = rest.firstIndex(of: quote) else { return nil }
            let inner = rest[..<close]
            if quote == "\"" && inner.contains("\\") { return nil }
            let after = rest[rest.index(after: close)...].trimmingCharacters(in: .whitespaces)
            guard after.isEmpty || after.hasPrefix("#") else { return nil }
            return "\(quote)\(inner)\(quote)"
        }
        let bare = value.split(separator: "#", maxSplits: 1).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        guard !bare.isEmpty, bare.allSatisfy({ $0.isLetter || $0.isNumber || "-_.".contains($0) }) else { return nil }
        return bare
    }

    /// The quoted value of `key = "value"` on `line`, if that is the line.
    private static func assignment(_ line: String, key: String) -> String? {
        guard let equals = line.firstIndex(of: "="),
              line[..<equals].trimmingCharacters(in: .whitespaces) == key else { return nil }
        let value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
        guard value.count >= 2, value.first == value.last, value.first == "\"" || value.first == "'" else { return nil }
        return String(value.dropFirst().dropLast())
    }
}
