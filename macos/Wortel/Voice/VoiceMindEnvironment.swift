import Foundation
import os

/// The environment the call's mind (`VoiceBrain`, through a `VoiceMind`)
/// starts with. Foundation only, so `VoiceMindEnvironmentTests` can hold it.
///
/// Since 2026-12-14 the mind runs on Claude Code, Pi, Codex, OpenCode or
/// Gemini CLI (`VoiceMindEngine`). Claude Code, Codex, OpenCode and Gemini
/// CLI start from
/// `base`: Wortel's own environment with every agent's session markers
/// dropped. Claude Code's is `make`, described below. Codex's (`codex`)
/// and OpenCode's (`openCode`) add only that engine's routing
/// (`isCodexRouting`, `isOpenCodeRouting`), and only from the session's
/// agent when it is that same engine: another agent's keys are its own,
/// and one engine is never handed another's. Codex gets a `CODEX_HOME` of
/// the call's own (`VoiceMindLaunch.makeCodexHome`), so none of the
/// user's MCP servers, plugins, hooks or projects load. Pi's (`pi`) is the
/// user's shell's, as their Pi has it in a terminal, its markers dropped
/// (the owner, 2026-12-14: a Pi mind is the user's Pi as they set it up).
///
/// What follows is Claude Code's.
///
/// Two things it must do at once (the privacy audit of 2026-12-14):
///
/// - **Keep the user's routing and opt-outs.** A person whose Claude Code
///   goes through Amazon Bedrock, Google Vertex AI, a proxy
///   (`ANTHROPIC_BASE_URL`) or a work key, or who turned off its
///   non-essential traffic, must have their call's words go the same way.
///   Until 2026-12-14 every `ANTHROPIC_` and `CLAUDE_CODE_` variable was
///   dropped, so those words went to Anthropic's consumer service on
///   whatever account `claude` was signed in with.
/// - **Tie the mind to no session.** It is nobody's agent: it must not
///   believe it is a nested run of another Claude Code (`CLAUDECODE`,
///   `CLAUDE_CODE_ENTRYPOINT`, `CLAUDE_CODE_SSE_PORT` and whatever marker
///   comes next), load Wortel's Stop hook (`CLAUDE_CODE_PLUGIN_DIRS`,
///   `AgentHooks`: a record from it would be read as the session's answer),
///   or carry a Wortel session's id. That is why the strip was added, on
///   2026-12-11 and 2026-12-12, and it stays: every `CLAUDE_CODE_` name is
///   still dropped unless it is routing or an opt-out (`isRouting`).
///
/// Where routing comes from, each laid over the one before, as Claude Code
/// would weigh them (2026-12-14, the review's finding that a `.zshrc`
/// export, the usual Bedrock setup, was missed):
///
/// 1. Wortel's own environment: launchd's, not the person's shell.
/// 2. The environment of the agent running in the session, read from the
///    kernel (`ProcessTable.environment(of:)`, `KERN_PROCARGS2`): the shell
///    it was started from, `.zshrc` exports and all. Not there when no
///    agent runs in the session, or the kernel won't say (Apple's own
///    binaries; Claude Code is node and answers). Its opt-outs, and its
///    route only when it names one (`agentRouting`).
/// 3. The `env` blocks of Claude Code's settings files, which `--setting-
///    sources ""` keeps the mind from loading: the user's, then the
///    managed one, the last winning (`settingsFiles`).
///
/// Only the routing names (`isRouting`) of 2 and 3 are taken. Never a
/// project's settings (`.claude/settings.json` and `settings.local.json`
/// in the session's folder): a cloned repository could set
/// `ANTHROPIC_BASE_URL`, a proxy or `NODE_EXTRA_CA_CERTS` there and have
/// the user's words and credentials sent to it, with none of Claude
/// Code's own prompt to trust the folder (the security review of
/// 2026-12-14; the version before read them).
enum VoiceMindEnvironment {
    /// The names the mind keeps from wherever they come: how Claude Code
    /// reaches a model and with what credentials, its proxy and
    /// certificates, which account folder it uses, and what it is told not
    /// to send.
    static func isRouting(_ name: String) -> Bool {
        if name.hasPrefix("ANTHROPIC_") { return true }
        if routingPrefixes.contains(where: name.hasPrefix) { return true }
        return routingNames.contains(name)
    }

    private static let routingPrefixes = [
        "CLAUDE_CODE_USE_",        // _BEDROCK, _VERTEX, _FOUNDRY
        "CLAUDE_CODE_SKIP_",       // _BEDROCK_AUTH, _VERTEX_AUTH, _FOUNDRY_AUTH
        "CLAUDE_CODE_DISABLE_",    // _NONESSENTIAL_TRAFFIC and the rest
        "CLAUDE_CODE_CLIENT_",     // mTLS: _CERT, _KEY, _KEY_PASSPHRASE
        "DISABLE_",                // _TELEMETRY, _ERROR_REPORTING, ...
        "AWS_",
        "VERTEX_REGION_",
    ]

    private static let routingNames: Set<String> = [
        "CLAUDE_CONFIG_DIR",
        "CLOUD_ML_REGION",
        "GOOGLE_APPLICATION_CREDENTIALS",
        "GOOGLE_CLOUD_PROJECT",
        "HTTP_PROXY", "HTTPS_PROXY", "NO_PROXY",
        "http_proxy", "https_proxy", "no_proxy",
        "NODE_EXTRA_CA_CERTS",
    ]

    /// Names that tie a process to a session, whatever their prefix.
    private static let sessionNames: Set<String> = [
        "CLAUDECODE", "CLAUDE_PID", "AI_AGENT", "WORTEL_SESSION_ID", "OSC7577_TOKEN",
        VoiceMindLaunch.urlVariable, VoiceMindLaunch.tokenVariable,
    ]

    /// `own` without what ties it to a session of any agent the mind can
    /// be: every `CLAUDE_CODE_`, `PI_`, `CODEX_` and `OPENCODE_` name but
    /// the routing of each (a Pi session's `PI_SESSION_FILE`, a Codex tool
    /// shell's `CODEX_THREAD_ID`, OpenCode's `OPENCODE_SESSION_ID` and
    /// server password, and whatever marker comes next), and the names
    /// of `sessionNames`. The base of every engine's environment.
    static func base(own: [String: String]) -> [String: String] {
        own.filter { name, _ in
            if sessionNames.contains(name) { return false }
            if name.hasPrefix("CLAUDE_CODE_") { return isRouting(name) }
            if name.hasPrefix("PI_") { return isPiRouting(name) }
            if name.hasPrefix("CODEX_") { return isCodexRouting(name) }
            if name.hasPrefix("OPENCODE_") { return isOpenCodeRouting(name) }
            if name.hasPrefix("GEMINI_") { return isGeminiRouting(name) }
            return true
        }
    }

    /// `own` without what ties it to a session, with the routing of the
    /// session's agent (`agent`) laid over it, and that of Claude Code's
    /// settings (`settings`) over both, as Claude Code itself lets its
    /// settings win.
    static func make(own: [String: String], agent: [String: String]? = nil,
                     settings: [String: String]) -> [String: String] {
        var environment = base(own: own)
        for (name, value) in agent ?? [:] where isRouting(name) {
            environment[name] = value
        }
        for (name, value) in settings where isRouting(name) {
            environment[name] = value
        }
        return environment
    }

    /// What the mind takes from `environment`, that of the agent running in
    /// the session: its job's root process alone, the agent itself, never
    /// a child it started (a tool's shell, a server with its own settings).
    /// Nil, nothing, when the kernel didn't answer for it.
    ///
    /// Its opt-outs always (`isOptOut`). The rest of the routing only when
    /// that environment names a route (`namesRoute`: Bedrock, Vertex,
    /// Foundry or `ANTHROPIC_BASE_URL`), and then with that route's own
    /// companions: its key or token, AWS and Google profile and region,
    /// proxies, certificates. Never a bare `ANTHROPIC_API_KEY` or
    /// `ANTHROPIC_AUTH_TOKEN` with no route: one exported for another agent
    /// (Pi, often a work key) would have billed the call to it, silently
    /// (an audit of 2026-12-14). Credentials without a route come from
    /// Wortel's environment and the user's settings alone, which is what
    /// the user's own Claude Code would use.
    static func agentRouting(_ environment: [String: String]?) -> [String: String]? {
        guard let environment else { return nil }
        let routed = namesRoute(environment)
        return environment.filter { isOptOut($0.key) || (routed && isRouting($0.key)) }
    }

    /// Whether `environment` sends Claude Code somewhere of its own:
    /// `CLAUDE_CODE_USE_BEDROCK`, `_VERTEX` or `_FOUNDRY` on, or an
    /// `ANTHROPIC_BASE_URL`.
    static func namesRoute(_ environment: [String: String]) -> Bool {
        let on = ["CLAUDE_CODE_USE_BEDROCK", "CLAUDE_CODE_USE_VERTEX", "CLAUDE_CODE_USE_FOUNDRY"].contains { name in
            guard let value = environment[name]?.trimmingCharacters(in: .whitespaces).lowercased() else { return false }
            return !["", "0", "false", "no", "off"].contains(value)
        }
        return on || !(environment["ANTHROPIC_BASE_URL"] ?? "").trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// What Claude Code is told not to send: taken from anywhere, as it
    /// only ever holds traffic back.
    static func isOptOut(_ name: String) -> Bool {
        name.hasPrefix("DISABLE_") || name.hasPrefix("CLAUDE_CODE_DISABLE_")
    }

    static let claudeFolderVariable = "CLAUDE_CONFIG_DIR"

    /// `own` with the folder of the Claude Code running in the session
    /// (`agent`, its environment): a call that thinks with the session's
    /// own agent is on its login and its settings. A work account kept in a
    /// folder of its own (`CLAUDE_CONFIG_DIR` in a `.zshrc`, which Wortel
    /// never sees) was dropped, and the call went to the account in
    /// `~/.claude` without a word (review of 2026-12-30). Only for that
    /// agent: another one's shell says nothing of Claude Code's login.
    /// None there is none here, as the session has it; an environment the
    /// kernel wouldn't give (nil) leaves Wortel's.
    static func withClaudeFolder(own: [String: String], agent: [String: String]?) -> [String: String] {
        guard let agent else { return own }
        var own = own
        own[claudeFolderVariable] = agent[claudeFolderVariable].flatMap { $0.isEmpty ? nil : $0 }
        return own
    }

    /// Whether a mind on the folder `kept` is on the one of the session's
    /// Claude Code now. One the kernel won't say is no reason to think not.
    static func sameClaudeFolder(_ kept: String?, agent: [String: String]?) -> Bool {
        guard agent != nil else { return true }
        return kept == withClaudeFolder(own: [:], agent: agent)[claudeFolderVariable]
    }

    /// Claude Code's settings files whose `env` counts, weakest first: the
    /// user's (`CLAUDE_CONFIG_DIR` in `environment`, Wortel's or, when the
    /// call thinks with the session's own Claude Code, that one's:
    /// `withClaudeFolder`; else `~/.claude`), then the managed one. No
    /// project's: see the top.
    static func settingsFiles(environment: [String: String], home: URL) -> [URL] {
        let user = environment[claudeFolderVariable].map { URL(fileURLWithPath: $0) }
            ?? home.appendingPathComponent(".claude")
        return [user.appendingPathComponent("settings.json"), managedSettings]
    }

    static let managedSettings = URL(fileURLWithPath: "/Library/Application Support/ClaudeCode/managed-settings.json")

    /// The routing of `files`' `env` blocks, each over the one before.
    static func settingsRouting(files: [URL]) -> [String: String] {
        var routing: [String: String] = [:]
        for file in files {
            guard let data = readSettings(file) else { continue }
            routing.merge(self.routing(inSettings: data)) { _, later in later }
        }
        return routing
    }

    /// A settings file's bytes: a regular file, at most `settingsLimit`,
    /// through a link (a dotfiles folder's): unresolved, a link read as no
    /// file at all, measured 2026-12-14. Anything else (a folder, a pipe, a
    /// huge file) is no settings.
    static func readSettings(_ url: URL) -> Data? {
        let url = url.resolvingSymlinksInPath()
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true, (values.fileSize ?? .max) <= settingsLimit else { return nil }
        return try? Data(contentsOf: url)
    }

    static let settingsLimit = 1 << 20

    // MARK: Pi and Codex (2026-12-14)

    /// What Pi reads to reach a model, from its own `--help`: every
    /// provider's `_API_KEY`, Anthropic's, OpenAI's and Azure's other names,
    /// Bedrock's AWS ones, Cloudflare's account and gateway, Google's
    /// project and credentials, where its login lives
    /// (`PI_CODING_AGENT_DIR`), and the proxies and certificates any agent
    /// goes through.
    static func isPiRouting(_ name: String) -> Bool {
        if name.hasSuffix("_API_KEY") { return true }
        if ["ANTHROPIC_", "OPENAI_", "AZURE_OPENAI_", "AWS_", "CLOUDFLARE_", "GOOGLE_"].contains(where: name.hasPrefix) {
            return true
        }
        return piNames.contains(name) || proxyNames.contains(name)
    }

    private static let piNames: Set<String> = [
        "PI_CODING_AGENT_DIR", "PI_PACKAGE_DIR", "PI_OFFLINE", "PI_CACHE_RETENTION",
    ]

    /// What Codex reads to reach a model: OpenAI's names, Azure's, its own
    /// key and certificate, where its login lives (`CODEX_HOME`, read for
    /// the user's own and replaced by the call's), and the proxies and
    /// certificates any agent goes through.
    static func isCodexRouting(_ name: String) -> Bool {
        if ["OPENAI_", "AZURE_"].contains(where: name.hasPrefix) { return true }
        return codexNames.contains(name) || proxyNames.contains(name)
    }

    private static let codexNames: Set<String> = [
        "CODEX_HOME", "CODEX_API_KEY", "CODEX_CA_CERTIFICATE", "SSL_CERT_FILE",
    ]

    private static let proxyNames: Set<String> = [
        "HTTP_PROXY", "HTTPS_PROXY", "NO_PROXY", "ALL_PROXY",
        "http_proxy", "https_proxy", "no_proxy", "all_proxy",
        "NODE_EXTRA_CA_CERTS",
    ]

    /// The environment `<command> --version` runs in (`VoiceMinds.
    /// isNewEnough`): the login shell's for an engine whose command is
    /// looked for there (`shell`, given when `prefersLoginShell`), else
    /// Wortel's (`own`), without session markers, with the command's
    /// folder first on PATH. A `pi` that is a wrapper may need a tool on
    /// the shell's PATH before it answers even `--version`: run from
    /// Wortel's bare PATH it failed and printed no version, so Pi was left
    /// out of Settings and a call chose Claude Code instead (measured
    /// 2026-12-15 on a Mac with such a wrapper). Pi is told to stay
    /// offline, so asking its version never reaches the network.
    static func version(shell: [String: String]?, own: [String: String], folder: String,
                        engine: VoiceMindEngine) -> [String: String] {
        var environment = (shell ?? own).filter { !isSessionMarker($0.key) }
        if engine == .pi {
            environment["PI_OFFLINE"] = "1"
            environment["PI_SKIP_VERSION_CHECK"] = "1"
        }
        environment["PATH"] = withFolder(folder, environment["PATH"])
        return environment
    }

    /// Which environment a call's Pi starts from (`PiMind.shellEnvironment`):
    /// the login shell's (`shell`, nil when it didn't answer), as `pi`
    /// typed in a new terminal has it; else the session Pi's (`agent`);
    /// else Wortel's (`own`).
    static func piShell(_ shell: [String: String]?, agent: [String: String]?, own: [String: String]) -> [String: String] {
        shell ?? agent ?? own
    }

    /// Pi's environment (the owner, 2026-12-14): the user's shell's, as
    /// their Pi has it in a terminal (`shell`: the login shell's, else the
    /// session Pi's, `piShell`), so a key a work setup's extension reads
    /// from a `.zshrc` export is there. Until then it was Wortel's with a
    /// short list of Pi's routing names, and such a setup said it wasn't
    /// logged in. Without what ties it to a session (`isSessionMarker`),
    /// with the call's own agent folder (`agentDir`, `VoiceMindLaunch.
    /// makePiAgentDir`; `--agent-dir` too, as Pi reads the variable before
    /// the flag in places), the tool server's URL and token for Wortel's
    /// extension, which takes them out again (`VoiceMindLaunch.
    /// piExtension`), and Pi's folder first on `PATH`, as Pi is a Node
    /// script that finds `node` there. Claude Code and Codex keep theirs.
    static func pi(shell: [String: String], agentDir: String, folder: String,
                   url: String, token: String) -> [String: String] {
        var environment = shell.filter { !isSessionMarker($0.key) }
        environment["PI_CODING_AGENT_DIR"] = agentDir
        environment["PI_OFFLINE"] = "1"
        environment["PI_SKIP_VERSION_CHECK"] = "1"
        environment[VoiceMindLaunch.urlVariable] = url
        environment[VoiceMindLaunch.tokenVariable] = token
        environment["PATH"] = withFolder(folder, environment["PATH"])
        return environment
    }

    /// Whether `name` ties a process to a session or to Wortel rather than
    /// saying how the user's tools work: `sessionNames` (Wortel's session
    /// and the call's own), a terminal host's (`GHOSTTY_`, `WORTEL_`,
    /// `CONDUCTOR_`, as `InheritedEnvironment` drops them), what Pi marks
    /// its own children with, and every `CLAUDE_CODE_`, `CODEX_` and
    /// `OPENCODE_` name but those engines' routing (`CLAUDECODE`,
    /// `CODEX_THREAD_ID`, `OPENCODE_SESSION_ID`, and whatever marker comes
    /// next).
    static func isSessionMarker(_ name: String) -> Bool {
        if sessionNames.contains(name) || piMarkers.contains(name) || name.hasPrefix("PI_SESSION") { return true }
        if ["GHOSTTY_", "WORTEL_", "CONDUCTOR_"].contains(where: name.hasPrefix) { return true }
        if name.hasPrefix("CLAUDE_CODE_") { return !isRouting(name) }
        if name.hasPrefix("CODEX_") { return !isCodexRouting(name) }
        if name.hasPrefix("OPENCODE_") { return !isOpenCodeRouting(name) }
        if name.hasPrefix("GEMINI_") { return !isGeminiRouting(name) }
        return false
    }

    private static let piMarkers: Set<String> = [
        "PI_CODING_AGENT", "PI_CODING_AGENT_SESSION_DIR", "PI_MODEL", "PI_PROVIDER", "PI_REASONING_LEVEL",
    ]

    /// The environment a login shell (`zsh -l -i`, bash, fish) prints for
    /// `shellEnvironmentScript`: the `NAME=value` entries between the
    /// markers, whatever a startup file printed before them. Nil when the
    /// markers aren't both there (a shell that stopped early).
    static func shellEnvironment(fromOutput output: String) -> [String: String]? {
        guard let begin = output.range(of: shellEnvironmentBegin + "\n"),
              let end = output.range(of: "\n" + shellEnvironmentEnd, options: .backwards),
              begin.upperBound <= end.lowerBound else { return nil }
        var environment: [String: String] = [:]
        for entry in output[begin.upperBound..<end.lowerBound].split(separator: "\0") {
            guard let equals = entry.firstIndex(of: "="), equals != entry.startIndex else { continue }
            environment[String(entry[..<equals])] = String(entry[entry.index(after: equals)...])
        }
        return environment.isEmpty ? nil : environment
    }

    /// What a login shell is asked to run: its environment, NUL-separated
    /// (a value may hold a newline), between two marker lines. The same
    /// words in zsh, bash and fish.
    static let shellEnvironmentScript = "echo \(shellEnvironmentBegin); /usr/bin/env -0; echo; echo \(shellEnvironmentEnd)"
    private static let shellEnvironmentBegin = "wortel-env-begin"
    private static let shellEnvironmentEnd = "wortel-env-end"

    /// Codex's environment: the base, the routing of the Codex running in
    /// the session (nil unless it is Codex), the variables its providers
    /// read their keys from (`variables`, `VoiceMindLaunch.codexRouting`),
    /// the call's own `CODEX_HOME` (`home`), the tool server's token, and
    /// Codex's folder first on `PATH`.
    static func codex(own: [String: String], agent: [String: String]?, variables: [String], home: String,
                      folder: String, token: String) -> [String: String] {
        var environment = base(own: own)
        let named = Set(variables)
        for (name, value) in agent ?? [:] where isCodexRouting(name) || named.contains(name) {
            environment[name] = value
        }
        environment["CODEX_HOME"] = home
        environment[VoiceMindLaunch.tokenVariable] = token
        environment["PATH"] = withFolder(folder, environment["PATH"])
        return environment
    }

    /// The user's own `CODEX_HOME`, where their login and `config.toml`
    /// are: the session's Codex's, else Wortel's, else `~/.codex`.
    static func userCodexHome(own: [String: String], agent: [String: String]?, home: URL) -> URL {
        let set = (agent?["CODEX_HOME"] ?? own["CODEX_HOME"]).flatMap { $0.isEmpty ? nil : $0 }
        return set.map { URL(fileURLWithPath: $0) } ?? home.appendingPathComponent(".codex")
    }

    /// The user's own Pi agent folder, where their login, models and
    /// settings are: the session's Pi's `PI_CODING_AGENT_DIR`, else
    /// Wortel's, else `~/.pi/agent`. A leading `~` is the home folder, as
    /// Pi reads it.
    static func userPiAgentDir(own: [String: String], agent: [String: String]?, home: URL) -> URL {
        guard let set = (agent?["PI_CODING_AGENT_DIR"] ?? own["PI_CODING_AGENT_DIR"]).flatMap({ $0.isEmpty ? nil : $0 }) else {
            return home.appendingPathComponent(".pi/agent")
        }
        if set == "~" { return home }
        if set.hasPrefix("~/") { return home.appendingPathComponent(String(set.dropFirst(2))) }
        return URL(fileURLWithPath: set)
    }

    // MARK: OpenCode (2026-12-14)

    /// What OpenCode reads to reach a model: every provider's `_API_KEY`
    /// (`OPENCODE_API_KEY` among them), the big providers' other names,
    /// and the proxies and certificates any agent goes through. Not where
    /// its files are (`XDG_*`, `OPENCODE_DB`): those are read to find the
    /// user's login (`userOpenCodeDatabase`) and replaced by the call's.
    static func isOpenCodeRouting(_ name: String) -> Bool {
        if name.hasSuffix("_API_KEY") { return true }
        if ["ANTHROPIC_", "OPENAI_", "AZURE_", "AWS_", "GOOGLE_", "VERTEX_", "OPENROUTER_"].contains(where: name.hasPrefix) {
            return true
        }
        return proxyNames.contains(name) || name == "SSL_CERT_FILE"
    }

    /// OpenCode's environment: the base, the routing of the OpenCode
    /// running in the session (nil unless it is OpenCode), and a home of
    /// the call's own (`home`: its config, data, state and cache folders,
    /// so none of the user's config, plugins, MCP servers or the background
    /// service's address is found), with the user's own database
    /// (`database`, where OpenCode keeps its login, beside its
    /// conversations: opened where it is, never copied), the call's config
    /// file (`config`), no project config and none of Claude Code's files
    /// (OpenCode reads `CLAUDE.md` and Claude Code's skills unless told
    /// not to), no update check or file watcher, the server's password, the
    /// tool server's token, and OpenCode's folder first on `PATH`.
    ///
    /// Its home, as OpenCode itself sees it (`OPENCODE_TEST_HOME`, which
    /// 2.4.3 reads in place of the user's home and for nothing else), is the
    /// call's too: OpenCode loads `~/.agents` (skills) whatever the `XDG_*`
    /// say, and `~/.claude` unless told not to, and keeps its Plan agent's
    /// files in `~/.opencode/plan`. 2.4.3 loads no config from `~/.opencode`
    /// (1.x did): an agent put there was not in its list, measured
    /// 2026-12-14. `HOME` stays the user's, so a provider's own files
    /// (`~/.aws`) are found as they are by the session's OpenCode.
    static func openCode(own: [String: String], agent: [String: String]?, home: String, database: String,
                         config: String?, password: String, folder: String, token: String) -> [String: String] {
        var environment = base(own: own)
        for (name, value) in agent ?? [:] where isOpenCodeRouting(name) {
            environment[name] = value
        }
        environment["XDG_CONFIG_HOME"] = home + "/config"
        environment["XDG_DATA_HOME"] = home + "/data"
        environment["XDG_STATE_HOME"] = home + "/state"
        environment["XDG_CACHE_HOME"] = home + "/cache"
        environment["OPENCODE_TEST_HOME"] = home
        environment["OPENCODE_DB"] = database
        if let config { environment["OPENCODE_CONFIG"] = config }
        for name in ["OPENCODE_DISABLE_PROJECT_CONFIG", "OPENCODE_DISABLE_CLAUDE_CODE", "OPENCODE_DISABLE_AUTOUPDATE",
                     "OPENCODE_DISABLE_FILEWATCHER"] {
            environment[name] = "1"
        }
        environment["OPENCODE_SERVER_PASSWORD"] = password
        environment[VoiceMindLaunch.tokenVariable] = token
        environment["PATH"] = withFolder(folder, environment["PATH"])
        return environment
    }

    /// The user's own OpenCode database, where their login is: the
    /// session's OpenCode's `OPENCODE_DB` or `XDG_DATA_HOME`, else
    /// Wortel's, else `~/.local/share/opencode/opencode.db`, as OpenCode
    /// 2.4.3 resolves it. Nil for one in memory (no login to use there).
    static func userOpenCodeDatabase(own: [String: String], agent: [String: String]?, home: URL) -> URL? {
        func value(_ name: String) -> String? {
            (agent?[name] ?? own[name]).flatMap { $0.isEmpty ? nil : $0 }
        }
        if let set = value("OPENCODE_DB") {
            guard set != ":memory:" else { return nil }
            if set.hasPrefix("/") { return URL(fileURLWithPath: set) }
            return userOpenCodeFolder(value("XDG_DATA_HOME"), home: home, fallback: ".local/share").appendingPathComponent(set)
        }
        return userOpenCodeFolder(value("XDG_DATA_HOME"), home: home, fallback: ".local/share").appendingPathComponent("opencode.db")
    }

    /// The user's own OpenCode config files, weakest first: `config.json`,
    /// `opencode.json` and `opencode.jsonc` of their config folder
    /// (`XDG_CONFIG_HOME/opencode` as Wortel itself was started with it,
    /// else `~/.config/opencode`). Nothing of a session's environment,
    /// neither a file `OPENCODE_CONFIG` names nor its `XDG_CONFIG_HOME`:
    /// either can be a project's (a `.envrc`), and a provider in that file
    /// can name a package OpenCode installs and runs (review of 8a348ba9).
    static func userOpenCodeConfigs(own: [String: String], home: URL) -> [URL] {
        let set = own["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : $0 }
        let folder = userOpenCodeFolder(set, home: home, fallback: ".config")
        return ["config.json", "opencode.json", "opencode.jsonc"].map { folder.appendingPathComponent($0) }
    }

    /// `<xdg>/opencode`, the XDG folder only when absolute.
    private static func userOpenCodeFolder(_ xdg: String?, home: URL, fallback: String) -> URL {
        let base = xdg.flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0) : nil } ?? home.appendingPathComponent(fallback)
        return base.appendingPathComponent("opencode")
    }

    // MARK: Gemini CLI (2026-12-14)

    /// What Gemini CLI reads to reach a model, from its code (0.73.0): the
    /// API key (`GEMINI_API_KEY`) and the model the user's shell names
    /// (`GEMINI_MODEL`), every `GOOGLE_` name (Vertex AI's key, project,
    /// location and credentials, a gateway's address, which sign-in is
    /// used), the machine's own credentials (`GEMINI_CLI_USE_COMPUTE_ADC`,
    /// `CLOUD_SHELL`, `GCLOUD_PROJECT`, `CLOUDSDK_CONFIG`), custom headers,
    /// and the proxies and certificates any agent goes through. Not where
    /// its files are (`GEMINI_CLI_HOME`: read to find the user's own, and
    /// replaced by the call's), its sandbox, its system prompt, nor what
    /// ties it to an editor.
    /// What a Gemini CLI `.env` file (`~/.gemini/.env`, which Gemini CLI loads
    /// into its environment) sets of the names a call routes by, as the
    /// shell's environment would say it: `true` and `false` as they are,
    /// anything else as "set", so a key is only ever known to be there, and
    /// its value is dropped as the line is read. A name the shell already
    /// has is the shell's (Gemini CLI never overrides the environment).
    static func geminiEnvFile(_ text: String, over shell: [String: String]) -> [String: String] {
        var merged = shell
        for raw in text.split(whereSeparator: \.isNewline) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#") { continue }
            if line.hasPrefix("export ") { line = String(line.dropFirst(7)).trimmingCharacters(in: .whitespaces) }
            guard let equals = line.firstIndex(of: "=") else { continue }
            let name = line[..<equals].trimmingCharacters(in: .whitespaces)
            var value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            if let quote = value.first, quote == "\"" || quote == "'" {
                value = String(value.dropFirst())
                if let end = value.firstIndex(of: quote) { value = String(value[..<end]) }
            } else if let hash = value.range(of: " #") {
                value = String(value[..<hash.lowerBound]).trimmingCharacters(in: .whitespaces)
            }
            guard isGeminiRouting(name), !value.isEmpty, (merged[name] ?? "").isEmpty else { continue }
            merged[name] = value == "true" || value == "false" ? value : "set"
        }
        return merged
    }

    static func isGeminiRouting(_ name: String) -> Bool {
        if name.hasPrefix("GOOGLE_") { return true }
        return geminiNames.contains(name) || proxyNames.contains(name) || name == "SSL_CERT_FILE"
    }

    private static let geminiNames: Set<String> = [
        "GEMINI_API_KEY", "GEMINI_MODEL", "GEMINI_API_KEY_AUTH_MECHANISM", "GEMINI_CLI_CUSTOM_HEADERS",
        "GEMINI_CLI_USE_COMPUTE_ADC", "CLOUD_SHELL", "GCLOUD_PROJECT", "CLOUDSDK_CONFIG",
    ]

    /// Gemini CLI's environment: Wortel's, without what ties it to a
    /// session, with the routing of the user's shell (`shell`: that of the
    /// Gemini CLI running in the session when it is the session's agent,
    /// else the login shell's, `VoiceMinds.shellEnvironment`), so a key
    /// exported from a `.zshrc` is there, a home of the call's own
    /// (`home`, `GEMINI_CLI_HOME`: its `.gemini` holds the call's settings
    /// and, as chats, whatever it saves, all removed with the call), its
    /// system prompt's file (`system`), no second process
    /// (`GEMINI_CLI_NO_RELAUNCH`: without it a child node with an 8 GB
    /// heap), and Gemini CLI's folder first on `PATH`, as it is a Node
    /// script that finds `node` there. The tool server's token isn't here:
    /// it goes in `session/new`, on stdin.
    static func gemini(own: [String: String], shell: [String: String], home: String, system: String,
                       folder: String) -> [String: String] {
        var environment = base(own: own)
        for (name, value) in shell where isGeminiRouting(name) { environment[name] = value }
        environment["GEMINI_CLI_HOME"] = home
        environment["GEMINI_SYSTEM_MD"] = system
        environment["GEMINI_CLI_NO_RELAUNCH"] = "1"
        environment["PATH"] = withFolder(folder, environment["PATH"])
        return environment
    }

    /// The user's own `.gemini` folder, where their settings and sign-in
    /// are: `GEMINI_CLI_HOME` as their shell (or Wortel) has it, else the
    /// home folder.
    static func userGeminiFolder(shell: [String: String]?, own: [String: String], home: URL) -> URL {
        let set = (shell?["GEMINI_CLI_HOME"] ?? own["GEMINI_CLI_HOME"]).flatMap { $0.isEmpty ? nil : $0 }
        return (set.map { URL(fileURLWithPath: $0) } ?? home).appendingPathComponent(".gemini")
    }

    private static func withFolder(_ folder: String, _ path: String?) -> String {
        let rest = (path ?? "/usr/bin:/bin:/usr/sbin:/sbin").split(separator: ":").map(String.init).filter { $0 != folder }
        return ([folder] + rest).joined(separator: ":")
    }

    /// `settingsRouting` on the file's bytes.
    static func routing(inSettings data: Data) -> [String: String] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let env = object["env"] as? [String: Any] else { return [:] }
        var routing: [String: String] = [:]
        for (name, value) in env where isRouting(name) {
            switch value {
            case let text as String: routing[name] = text
            case let number as NSNumber: routing[name] = number.stringValue
            default: continue
            }
        }
        return routing
    }
}

/// Asking the user's login shell, with a limit that holds.
enum LoginShell {
    /// What the user's login shell printed for `argv`, or nil after five
    /// seconds whatever happens. `runTool` stops the shell at four and
    /// then reads its output to the end; the review of 2026-12-14 feared a
    /// program a startup file leaves in the background could hold that end
    /// back for ever. It didn't, measured (`testLoginShellAnswerHasALimit
    /// ThatHolds`), but a call or the Model row must never wait on a
    /// shell, so the limit is this function's own. A read given up on
    /// finishes on its own thread.
    static func ask(_ argv: [String], limit: Duration = .seconds(5)) async -> String? {
        let answered = OSAllocatedUnfairLock(initialState: false)
        return await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            let finish: @Sendable (String?) -> Void = { output in
                let first = answered.withLock { done in
                    defer { done = true }
                    return !done
                }
                if first { continuation.resume(returning: output) }
            }
            Task.detached {
                let result = await GitService.runTool(argv, environment: ProcessInfo.processInfo.environment,
                                                      in: NSHomeDirectory(), timeout: 4)
                finish(result.stdout)
            }
            Task.detached {
                try? await Task.sleep(for: limit)
                finish(nil)
            }
        }
    }
}

/// The folders a call makes in the temporary directory, and the sweep of ones
/// a crash or a force quit left (2026-12-14). A call's folder holds its mind's
/// private home: a Gemini CLI's chats and, after a token refresh, a real
/// OAuth file; a Codex home's copy of its login. It is removed when the call
/// ends or Wortel quits, which a crash or a force quit never reaches.
///
/// Only Wortel's own names count: `wortel-voice-`, `wortel-voice-home-` and
/// `wortel-voice-models-`, each followed by a UUID and nothing else, a real
/// directory (never a link) made more than a day ago, which no call lasts.
/// OpenCode's work folder has its own sweep (`OpenCodeMind.sweepLeftovers`).
enum VoiceCallFolders {
    static let staleAfter: TimeInterval = 24 * 60 * 60

    /// This run's folders not removed yet: what a quit takes along
    /// (`VoiceMindProcess.endAllForQuit`). A quit during a call, or in the
    /// half hour its mind is kept, left them for a day or more (review of
    /// 2026-12-30).
    @MainActor private(set) static var open: Set<URL> = []

    /// A folder of a call's, `prefix` one of the three, not made yet.
    @MainActor static func new(_ prefix: String) -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(prefix + UUID().uuidString)
        open.insert(folder)
        return folder
    }

    @MainActor static func remove(_ folder: URL) {
        open.remove(folder)
        try? FileManager.default.removeItem(at: folder)
    }

    /// Removed once its mind's process has surely gone, as a call's is
    /// (`VoiceBrain.end`). A list of models removed its folder at once: a
    /// login refreshed in that moment had nowhere to be written, and the
    /// user's own file kept the spent one (review of 2026-12-30).
    @MainActor static func removeOnceEnded(_ folder: URL) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { remove(folder) }
    }

    @MainActor static func removeAll() { open.forEach(remove) }

    static func isOurs(_ name: String) -> Bool {
        ["wortel-voice-", "wortel-voice-home-", "wortel-voice-models-"].contains { prefix in
            name.hasPrefix(prefix) && UUID(uuidString: String(name.dropFirst(prefix.count))) != nil
        }
    }

    /// Removes what is stale in `directory`, not `keeping`; how many went.
    /// `removeItem` takes a link inside a folder away, never what it points at.
    @discardableResult
    static func sweep(in directory: URL = FileManager.default.temporaryDirectory, now: Date = Date(),
                      keeping: URL? = nil) -> Int {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .creationDateKey, .contentModificationDateKey]
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys, options: []) else { return 0 }
        var removed = 0
        for entry in entries where isOurs(entry.lastPathComponent) && entry.lastPathComponent != keeping?.lastPathComponent {
            guard let values = try? entry.resourceValues(forKeys: Set(keys)),
                  values.isSymbolicLink != true, values.isDirectory == true,
                  let made = values.creationDate ?? values.contentModificationDate,
                  now.timeIntervalSince(made) > staleAfter else { continue }
            if (try? FileManager.default.removeItem(at: entry)) != nil { removed += 1 }
        }
        return removed
    }
}
