import Foundation

/// What an agent is called, by its command: "Claude Code", "Codex", "Pi",
/// "OpenCode", "Gemini CLI". One table, for the welcome's tiles
/// (`WelcomeModel.displayName`) and for the voice call, which names the
/// agent in the session to its mind (`VoiceText.agentName`).
enum AgentNames {
    static func displayName(_ command: String) -> String {
        if let known = ReportedStatus.knownReporters[command] {
            return command == "opencode" ? "OpenCode" : known.name
        }
        switch command {
        case "gemini": return "Gemini CLI"
        case "cursor-agent": return "Cursor"
        case "goose": return "Goose"
        case "aider": return "Aider"
        case "cline": return "Cline"
        case "amp": return "Amp"
        case "grok": return "Grok"
        case "agy": return "Antigravity"
        default: return command
        }
    }
}
