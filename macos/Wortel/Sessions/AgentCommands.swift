import Foundation

/// The agents Wortel knows by the name of their command.
///
/// One list in Swift. The shell integration has the same names six times
/// over (two classifiers in each of zsh, bash and fish, which cannot share a
/// file), and `AgentCommandsTests` reads all six and fails when one drifts.
///
/// Knowing a name is never required: detection works for an agent Wortel has
/// not heard of, and Settings' field takes any command. The list is only
/// what the field's pull-down can offer without being asked.
enum AgentCommands {
    /// In the shell integration's own order.
    static let detected = [
        "claude", "pi", "aider", "codex", "cursor-agent", "gemini", "opencode",
        "goose", "cline", "ollama", "llm", "crush", "amp", "grok", "agy",
    ]

    /// What the pull-down may offer when found on the Mac. `ollama` and `llm`
    /// are left out: typed bare they print their usage and exit, so neither
    /// is something a new session could start with.
    static let offered = detected.filter { !["ollama", "llm"].contains($0) }

    /// The known agent a command line starts (`claude` in `devx claude
    /// --model opus`), or nil. For what a new session is called before its
    /// agent names it: an unknown command is no promise a title will come.
    static func agent(in line: String) -> String? {
        AgentCommandLine.words(line.trimmingCharacters(in: .whitespacesAndNewlines))
            .lazy.compactMap(named)
            .first
    }

    /// The agent one word names, as the shell integration's
    /// `_ghostty_wortel_agent_name` reads it: the program, or the package a
    /// runner fetches it as, without a version pin.
    static func named(_ word: String) -> String? {
        if word == "@opencode/cli" || word.hasPrefix("@opencode/cli@") { return "opencode" }
        var name = (word as NSString).lastPathComponent
        if let at = name.dropFirst().firstIndex(of: "@") {
            guard isPin(name[name.index(after: at)...]) else { return nil }
            name = String(name[..<at])
        }
        if detected.contains(name) { return name }
        return aliases[name]
    }

    /// What may follow `@` for it to be a version: `1.2.3` or a tag. The
    /// `pi@raspberrypi.local` of an `ssh` line is a user at a host.
    private static func isPin(_ text: Substring) -> Bool {
        if ["latest", "next", "beta"].contains(String(text)) { return true }
        return text.first?.isNumber == true && text.split(separator: ".").count <= 3
    }

    /// Package and second command names, in the shell integration's words.
    private static let aliases = [
        "claude-code": "claude", "pi-coding-agent": "pi", "gemini-cli": "gemini",
        "opencode-ai": "opencode", "opencode2": "opencode", "aider-chat": "aider",
        // Not `antigravity`: that is the Antigravity editor's own command,
        // which opens a window and returns, like `code`.
        "gork": "grok",
    ]
}
