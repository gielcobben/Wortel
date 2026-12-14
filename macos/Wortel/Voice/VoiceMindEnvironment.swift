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
/// Where routing comes from. Wortel's own environment is launchd's, not the
/// person's shell: what a `.zshrc` exports never reaches it. The mind runs
/// with `--setting-sources ""` (none of the user's settings, hooks, plugins
/// or permissions), which drops the `env` block of Claude Code's own
/// settings too, so the routing names of that block are read here and
/// passed as variables (`settingsRouting`), over Wortel's own. A `.zshrc`
/// export is still not seen: the open item, in `docs/voice-call.md`.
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

    /// `own` without what ties it to a session, with the routing of
    /// Claude Code's settings (`settings`, already narrowed or not) laid
    /// over it, as Claude Code itself lets its settings win.
    static func make(own: [String: String], settings: [String: String]) -> [String: String] {
        var environment = own.filter { name, _ in
            if sessionNames.contains(name) { return false }
            if name.hasPrefix("CLAUDE_CODE_") { return isRouting(name) }
            return true
        }
        for (name, value) in settings where isRouting(name) {
            environment[name] = value
        }
        return environment
    }

    /// The routing names of the `env` block in Claude Code's user settings
    /// (`settings.json` in `CLAUDE_CONFIG_DIR`, or `~/.claude`), and
    /// nothing else of the file. Empty when there is none, or it doesn't
    /// read.
    static func settingsRouting(environment: [String: String] = ProcessInfo.processInfo.environment,
                                home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [String: String] {
        let folder = environment["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0) }
            ?? home.appendingPathComponent(".claude")
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("settings.json")) else { return [:] }
        return routing(inSettings: data)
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
