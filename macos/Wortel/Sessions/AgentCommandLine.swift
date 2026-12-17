import Foundation

/// What an agent's launch line tells a resume: how the agent was started, and
/// the flags that set how it runs.
///
/// A resume used to be the bare agent and its resume flag, so
/// `claude --dangerously-skip-permissions --model opus` came back as
/// `claude --resume <id>`: the same conversation, asking for permission at
/// every step on another model. And `CLAUDE_CONFIG_DIR=… claude` or
/// `devx pi` came back without what put the agent on its feet, which either
/// failed to start or opened the wrong account's conversations.
///
/// The line is the one the shell integration recorded (`argv=` in the
/// marker): one line, as typed with aliases expanded, never evaluated. So
/// only what can be carried **without a shell reading it** is carried: plain
/// words, no quotes, no expansions. Anything else is left out rather than
/// guessed at, and the resume is still the right conversation.
enum AgentCommandLine {
    /// The words of the agent's own command, split on spaces as the marker
    /// stores it, up to the first `;`, `&&`, `||`, `|` or `&`. The marker
    /// records the line from the agent to its end, so in `claude; codex -m x`
    /// the `-m x` is codex's, and must not become claude's on a resume.
    static func words(_ argv: String?) -> [String] {
        var words: [String] = []
        for word in argv?.split(separator: " ") ?? [] {
            if separators.contains(String(word)) { break }
            if word.hasSuffix(";") {
                if word.count > 1 { words.append(String(word.dropLast())) }
                break
            }
            words.append(String(word))
        }
        return words
    }

    private static let separators: Set<String> = [";", "&&", "||", "|", "&", "|&"]

    /// A word a shell reads back as itself: nothing to expand, quote or split.
    static func isPlain(_ word: String) -> Bool {
        !word.isEmpty && word.unicodeScalars.allSatisfy { plain.contains($0) }
    }

    private static let plain = CharacterSet.alphanumerics
        .union(CharacterSet(charactersIn: "_./:@%+=,~-"))

    /// Whether a command line is one simple command, safe to run again as
    /// typed. `ollama run x; rm -rf build` is not: re-running it re-runs the
    /// `rm`. Nor is a heredoc, which the marker flattened onto one line.
    /// A `NAME='value'` in front is read by a shell exactly as written
    /// (`isLiteralAssignment`), so what is inside its quotes doesn't count:
    /// `OPENCODE_CLI_CONFIG_CONTENT='{"tabs":…}' opencode` is one command.
    static func isSimple(_ argv: String) -> Bool {
        !afterLiteralAssignments(argv).unicodeScalars.contains { unsafe.contains($0) }
    }

    /// `argv` from the first word that is not a leading `NAME='value'`.
    static func afterLiteralAssignments(_ argv: String) -> Substring {
        var rest = Substring(argv)
        while true {
            rest = rest.drop(while: { $0 == " " || $0 == "\t" })
            guard let equals = rest.firstIndex(of: "="),
                  rest[rest.index(after: equals)...].first == "'",
                  let close = rest[rest.index(equals, offsetBy: 2)...].firstIndex(of: "'")
            else { return rest }
            let end = rest.index(after: close)
            guard isLiteralAssignment(String(rest[..<end])),
                  end == rest.endIndex || rest[end] == " " || rest[end] == "\t"
            else { return rest }
            rest = rest[end...]
        }
    }

    private static let unsafe = CharacterSet(charactersIn: ";&|<>`$(){}\n\\")

    /// The words that start the agent, as typed: leading `NAME=value`
    /// assignments and any wrapper (`devx`, `nohup`, a path), up to and
    /// including the agent's own name. nil when the agent isn't named by a
    /// plain word of its own (`npx @anthropic-ai/claude-code`), or something in
    /// front of it needs a shell to read; the caller then uses the bare name.
    ///
    /// `exec` is dropped: typed into a fresh shell it would replace that shell
    /// with the agent, which is how the session was started, but not a thing a
    /// resume should do on the user's behalf.
    static func launcher(agent: String, argv: String?) -> [String]? {
        let words = words(argv)
        guard let index = words.firstIndex(where: { names(agent, $0) }) else { return nil }
        let front = words[...index].filter { $0 != "exec" }
        guard front.allSatisfy({ isPlain($0) || isLiteralAssignment($0) }) else { return nil }
        return Array(front)
    }

    /// `NAME='value'`: an environment prefix whose value is in single quotes,
    /// which a shell reads back as exactly those characters. How a JSON
    /// setting is passed (`OPENCODE_CLI_CONFIG_CONTENT='{"tabs":{"mode":"off"}}'
    /// opencode`), and leaving it out brought the agent back without it. A
    /// value with a space in it is several words in the marker, and is still
    /// left out.
    static func isLiteralAssignment(_ word: String) -> Bool {
        guard let equals = word.firstIndex(of: "="),
              let first = word.first, first == "_" || first.isASCII && first.isLetter,
              word[..<equals].allSatisfy({ $0 == "_" || $0.isASCII && ($0.isLetter || $0.isNumber) })
        else { return false }
        let value = word[word.index(after: equals)...]
        guard value.count >= 2, value.first == "'", value.last == "'" else { return false }
        return !value.dropFirst().dropLast().contains { $0 == "'" || $0.isNewline }
    }

    /// Whether `word` is the agent: its name or a second command it is
    /// installed as, or a path ending in one.
    private static func names(_ agent: String, _ word: String) -> Bool {
        ([agent] + (otherCommands[agent] ?? [])).contains { word == $0 || word.hasSuffix("/" + $0) }
    }

    /// OpenCode V2 is also `opencode2`, beside a 1.x that kept `opencode`:
    /// resumed as typed, or the wrong one would start.
    private static let otherCommands = ["opencode": ["opencode2"]]

    /// The flags on the line that set how `agent` runs, in the order typed,
    /// ready to go on a resume. Only flags known to mean the same on a resume
    /// (`flagTable`), and only with a plain value; the conversation flags
    /// (`--resume`, `--continue`, `--session`), one-shot modes and prompts are
    /// never carried, because the resume names its own conversation.
    static func carriedFlags(agent: String, argv: String?) -> [String] {
        guard let table = flagTable[agent] else { return [] }
        let words = words(argv)
        guard let start = words.firstIndex(where: { names(agent, $0) }) else { return [] }
        var carried: [String] = []
        var index = start + 1
        while index < words.count {
            let word = words[index]
            index += 1
            if table.bare.contains(word) {
                carried.append(word)
            } else if let equals = word.firstIndex(of: "="), word.hasPrefix("-"),
                      table.valued.contains(String(word[..<equals])) {
                if isPlain(String(word[word.index(after: equals)...])) { carried.append(word) }
            } else if table.valued.contains(word), index < words.count, !words[index].hasPrefix("-") {
                let value = words[index]
                index += 1
                if isPlain(value) { carried += [word, value] }
            }
        }
        return carried
    }

    /// The resume to type: how the agent was started, then `resume` (the
    /// agent's own words for "this conversation"), then the carried flags.
    /// Codex takes its options after its `resume` and `fork` subcommands, so
    /// they go between it and the conversation.
    static func command(agent: String, argv: String?, resume: [String]) -> String {
        let launcher = launcher(agent: agent, argv: argv) ?? [agent]
        let flags = carriedFlags(agent: agent, argv: argv)
        let tail: [String]
        if let first = resume.first, first == "resume" || first == "fork" {
            tail = [first] + flags + resume.dropFirst()
        } else {
            tail = resume + flags
        }
        return (launcher + tail).joined(separator: " ")
    }

    /// A line that starts Gemini CLI, with `--session-id <id>` after the
    /// command, so the conversation it makes has an id Wortel knows from the
    /// start and a resume can name it (two Gemini CLIs in one folder both
    /// came back in the folder's latest conversation, as `--resume` alone
    /// resumes it). Only a plain line, and only for an interactive new
    /// conversation: unchanged when it already names one (`--resume`,
    /// `--session-id`, `--session-file`), runs once and exits (a prompt,
    /// `--version`, a list), is a subcommand (`gemini mcp`), or has a flag
    /// bunched with others (`-yd`), where what is meant can't be told.
    /// Gemini CLI 0.73's `--help` is where the flags are from (2026-12-14).
    ///
    /// Only for a Gemini CLI that has the flag: it parses with yargs'
    /// `.strict()`, so one without it exits with "Unknown argument:
    /// session-id" and the session never starts. `version` is the one the
    /// login shell runs (`SessionManager.geminiVersion`); not known, not
    /// pinned (a session still comes back in its own conversation when it
    /// can be told from the folder's files, `AgentConversation.Gemini.started`).
    static func pinningGeminiSession(_ line: String, version: String?,
                                     id: String = UUID().uuidString.lowercased()) -> String {
        guard takesGeminiSessionID(version: version) else { return line }
        let body = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isSimple(body) else { return line }
        let words = body.split(separator: " ").map(String.init)
        guard let at = words.firstIndex(where: { names("gemini", $0) }),
              words[..<at].allSatisfy({ isLiteralAssignment($0) || $0 == "exec" || isPlain($0) && $0.contains("=") })
        else { return line }
        let rest = words[(at + 1)...]
        for word in rest {
            let flag = word.split(separator: "=", maxSplits: 1).first.map(String.init) ?? word
            if geminiNotNew.contains(flag) || geminiSubcommands.contains(word) { return line }
            if flag.hasPrefix("-"), !flag.hasPrefix("--"), flag.count > 2 { return line }
        }
        var pinned = words
        pinned.insert(contentsOf: ["--session-id", id], at: at + 1)
        return pinned.joined(separator: " ") + (line.hasSuffix("\n") ? "\n" : "")
    }

    /// The first Gemini CLI with `--session-id`: 0.41.0, found by unpacking
    /// the published packages of 0.30 to 0.45 (2026-12-14): the option is
    /// defined from 0.41.0 and in none before, 0.40.1 included. Only 0.73.0
    /// was run; the ones between are taken on the flag's description.
    static let geminiSessionIDSince = "0.41.0"

    static func takesGeminiSessionID(version: String?) -> Bool {
        guard let version, AgentVersion.isVersion(version) else { return false }
        return !AgentVersion.isOlder(version, than: geminiSessionIDSince)
    }

    private static let geminiNotNew: Set<String> = [
        "-r", "--resume", "--session-id", "--session-file", "--list-sessions", "--delete-session",
        "-p", "--prompt", "-o", "--output-format", "-h", "--help", "-v", "--version",
        "-l", "--list-extensions", "--list-models", "--acp", "--experimental-acp",
    ]
    private static let geminiSubcommands: Set<String> = [
        "mcp", "extensions", "extension", "skills", "skill", "hooks", "hook", "gemma", "models",
    ]

    /// Whether `id` can be typed into a shell as it is: every exact resume
    /// puts a conversation id on a command line, and the ids come from files
    /// other programs wrote.
    static func isSafeID(_ id: String) -> Bool {
        id.count <= 128 && !id.hasPrefix("-") && id.unicodeScalars.allSatisfy { idCharacters.contains($0) }
    }

    private static let idCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))

    private struct Flags {
        let bare: Set<String>
        let valued: Set<String>
    }

    /// Flags that set how an agent runs and mean the same on a resume, from
    /// each agent's own `--help` (Claude Code 2.1, Pi, Codex). Deliberately a
    /// list of what to keep rather than of what to drop: an unknown flag might
    /// take a value, and dropping the flag but keeping the value would turn it
    /// into a prompt.
    private static let flagTable: [String: Flags] = [
        "claude": Flags(
            bare: ["--dangerously-skip-permissions", "--allow-dangerously-skip-permissions",
                   "--chrome", "--no-chrome", "--ide", "--verbose", "--bare",
                   "--disable-slash-commands", "--brief"],
            valued: ["--model", "--permission-mode", "--effort", "--fallback-model", "--agent",
                     "--settings", "--add-dir", "--mcp-config", "--plugin-dir", "--autocompact"]),
        "pi": Flags(
            bare: ["--no-tools", "-nt", "--no-builtin-tools", "-nbt", "--no-extensions", "-ne",
                   "--no-skills", "-ns", "--no-context-files", "-nc", "--approve", "-a",
                   "--no-approve", "-na", "--offline", "--no-themes", "--no-prompt-templates", "-np"],
            valued: ["--model", "--provider", "--thinking", "--models", "--tools", "-t",
                     "--exclude-tools", "-xt", "--extension", "-e", "--skill", "--session-dir",
                     "--prompt-template", "--theme"]),
        "codex": Flags(
            bare: ["--dangerously-bypass-approvals-and-sandbox", "--full-auto", "--search", "--oss"],
            valued: ["--model", "-m", "--ask-for-approval", "-a", "--sandbox", "-s",
                     "--profile", "-p", "-c", "--config", "--cd", "-C", "--add-dir"]),
        // OpenCode V2's `--help` (2.4.3). `--auto` approves on its own;
        // `--standalone` and `--server` say which server the conversation is
        // on, so a resume without them looks for it on another.
        "opencode": Flags(
            bare: ["--auto", "--standalone"],
            valued: ["--server"]),
        // Grok Build's `--help` (1.0.112, 2026-12-17).
        "grok": Flags(
            bare: ["--always-approve", "--disable-web-search", "--fullscreen", "--minimal",
                   "--no-alt-screen", "--no-memory", "--no-plan", "--no-subagents"],
            valued: ["--model", "-m", "--permission-mode", "--reasoning-effort", "--effort",
                     "--agent", "--add-dir", "--allow", "--deny", "--disallowed-tools", "--tools",
                     "--sandbox", "--rules"]),
        // Antigravity CLI's `--help` (1.5.32, 2026-12-17). `--project`
        // says where its conversations are kept, so a resume without it
        // looks in the default one.
        "agy": Flags(
            bare: ["--dangerously-skip-permissions", "--sandbox"],
            valued: ["--model", "--effort", "--mode", "--agent", "--add-dir", "--project", "--settings"]),
    ]
}
