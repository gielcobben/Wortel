import Foundation

/// Reads a session name out of the terminal title an agent CLI sets.
///
/// Claude Code names its own conversations: the moment you send a first prompt
/// it asks a small model for a title ("Debug git panel display issues with
/// worktrees"), keeps it for the life of the conversation, and pushes it into
/// the terminal title as `✳ <title>` at rest and `◐ <title>` (animated glyph)
/// while working. `/rename` replaces the text; a new conversation gets a new
/// one. That is exactly the name a sidebar row wants, arriving seconds after
/// the first prompt, generated from the conversation rather than from a screen
/// scrape, and it costs no model call of ours. So the title is the first
/// source of a session's name, and this is the parser.
///
/// The leading glyph is the tell. A shell's own title (`user@host: ~/dir`, or
/// the running command) never starts with one, so a title without a marker is
/// not an agent's and is ignored rather than adopted. What follows the marker
/// still needs a filter: some agents put *state* there ("✦ Working", "◇ Ready",
/// "✋ Action Required"), which would otherwise become a session called
/// "Working".
///
/// Pure and Foundation-only so `AgentTitleTests` can pin it without the app
/// shell: a wrong parse doesn't throw, it renames a session to a spinner frame.
enum AgentTitle {
    /// The name an agent's title carries, or nil when `title` is not an
    /// agent-authored title, or carries state rather than a name.
    ///
    /// `placeholder` is the name the session would have anyway (its directory);
    /// an agent that echoes that back has not said anything worth renaming for.
    ///
    /// `folder` is the session's folder name, which Gemini CLI puts in
    /// brackets after its state word; it defaults to the placeholder (they
    /// differ for a session at home, whose placeholder is `~`).
    ///
    /// `agent` is the agent the session is running, for one whose name
    /// comes without a marker (`grokName`).
    static func sessionName(fromTitle title: String, placeholder: String? = nil, folder: String? = nil,
                            agent: String? = nil) -> String? {
        if agent == "grok", let name = grokName(fromTitle: title) {
            guard !isState(name, folder: folder ?? placeholder), name != placeholder else { return nil }
            return name
        }
        var scalars = title.unicodeScalars[...]
        var markers = 0
        while let first = scalars.first {
            if isMarker(first) {
                markers += 1
            } else if !CharacterSet.whitespaces.contains(first) {
                break
            }
            scalars.removeFirst()
        }
        guard markers > 0 else { return nil }

        let name = String(Substring(scalars))
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        guard !name.isEmpty else { return nil }
        // What follows a marker is a list of states, not a name: Grok's
        // working title is `⠧ - Responding - <name> - grok`.
        guard !name.hasPrefix("- ") else { return nil }
        guard !isState(name, folder: folder ?? placeholder) else { return nil }
        if let placeholder, name == placeholder { return nil }
        return name
    }

    /// The name in Grok's title, which is its items joined by ` - ` and
    /// ends in `grok` (`title.items`, by default action-required, spinner,
    /// activity, session-name, grok; 1.0.112, 2026-12-17). At rest only the
    /// name is left in front, and that is the one taken: `Fix the login
    /// redirect - grok`. While it works a spinner frame leads, and when it
    /// waits, `Action required`; neither is taken, and it is at rest again
    /// within a turn. A title that is only `grok` has no name yet.
    static func grokName(fromTitle title: String) -> String? {
        let suffix = " - grok"
        guard title.hasSuffix(suffix) else { return nil }
        let name = String(title.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
        guard let first = name.unicodeScalars.first, !isMarker(first),
              !name.lowercased().hasPrefix("action required") else { return nil }
        return name
    }

    /// The glyphs agent CLIs lead their titles with. Claude Code has used a
    /// braille spinner, the half-circle frames, and the dingbat asterisks
    /// (`✳` at rest, `✢✶✻✽` as frames) across versions; Gemini CLI uses `✦`,
    /// `⏲`, `◇` and `✋`. Wide on purpose: a frame this misses turns a
    /// perfectly good title into "not an agent's", and that failure is silent.
    private static func isMarker(_ s: Unicode.Scalar) -> Bool {
        switch s.value {
        case 0x2722...0x2749, // dingbat stars and asterisks, ✳ among them
             0x25D0...0x25D3, // ◐◑◒◓
             0x2800...0x28FF, // braille spinner frames
             0x23F2, 0x23FA,  // ⏲ ⏺
             0x25C7, 0x25CF, 0x25CB, 0x25C6, // ◇ ● ○ ◆
             0x270B,          // ✋
             0x2022, 0x00B7:  // • ·
            return true
        default:
            return false
        }
    }

    /// Titles that describe the agent rather than the work. Compared
    /// case-insensitively and whole, so "Ready to merge" is still a name.
    private static let stateWords: Set<String> = [
        "working", "ready", "thinking", "idle", "busy", "done",
        "action required", "waiting", "waiting for input",
        "claude", "claude code", "codex", "gemini", "gemini cli", "aider",
        "grok", "antigravity", "agy",
    ]

    private static func isState(_ name: String, folder: String?) -> Bool {
        let lowered = name.lowercased()
        if stateWords.contains(lowered) || stateWords.contains(withoutContext(lowered, folder: folder?.lowercased())) {
            return true
        }
        // Codex prefixes "[ ! ] Action Required"; a name that *contains* the
        // phrase is a status line whatever surrounds it.
        return lowered.contains("action required")
    }

    /// A state word with what Gemini CLI puts after it: 0.73 ends its titles
    /// with the folder or `CLI_TITLE` in brackets, and a working title
    /// with no thought to show says "Working…" (`◇  Ready (wortel)`,
    /// `⏲  Working… (wortel)`, measured in its source 2026-12-14). Taken
    /// off, so the state word is what is compared: with `(wortel)` on, an
    /// unnamed Gemini session was named "Ready (wortel)". Only a bracket at
    /// the very end, and only when it holds the session's folder (a title
    /// like "Ready (to ship)" is a name), and an ellipsis on the word
    /// before it.
    private static func withoutContext(_ name: String, folder: String?) -> String {
        var name = Substring(name)
        if name.hasSuffix(")") {
            // The bracket that closes the last one, folder names holding brackets too.
            var depth = 0
            var open: Substring.Index?
            for index in name.indices.reversed() {
                if name[index] == ")" { depth += 1 }
                if name[index] == "(" { depth -= 1 }
                if depth == 0 { open = index; break }
            }
            if let open, open != name.startIndex, name[name.index(before: open)] == " ",
               let folder, name[name.index(after: open)..<name.index(before: name.endIndex)] == folder {
                name = name[..<open].dropLast()
            }
        }
        for ellipsis in ["\u{2026}", "..."] where name.hasSuffix(ellipsis) {
            name = name.dropLast(ellipsis.count)
        }
        return String(name)
    }
}
