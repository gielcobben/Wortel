import Foundation

/// The environment the call's mind (`VoiceBrain`, a `claude -p`) starts
/// with. Foundation only, so `VoiceMindEnvironmentTests` can hold it.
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
        "CLAUDECODE", "CLAUDE_PID", "AI_AGENT", "WORTEL_SESSION_ID",
    ]

    /// `own` without what ties it to a session, with the routing of the
    /// session's agent (`agent`) laid over it, and that of Claude Code's
    /// settings (`settings`) over both, as Claude Code itself lets its
    /// settings win.
    static func make(own: [String: String], agent: [String: String]? = nil,
                     settings: [String: String]) -> [String: String] {
        var environment = own.filter { name, _ in
            if sessionNames.contains(name) { return false }
            if name.hasPrefix("CLAUDE_CODE_") { return isRouting(name) }
            return true
        }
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

    /// Claude Code's settings files whose `env` counts, weakest first: the
    /// user's (`CLAUDE_CONFIG_DIR` from Wortel's environment, else
    /// `~/.claude`; not the agent's, which is another agent's as often as
    /// not), then the managed one. No project's: see the top.
    static func settingsFiles(environment: [String: String], home: URL) -> [URL] {
        let user = environment["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0) }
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

    /// A settings file's bytes: a regular file, at most `settingsLimit`.
    /// Anything else (a folder, a pipe, a huge file) is no settings.
    static func readSettings(_ url: URL) -> Data? {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true, (values.fileSize ?? .max) <= settingsLimit else { return nil }
        return try? Data(contentsOf: url)
    }

    static let settingsLimit = 1 << 20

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
