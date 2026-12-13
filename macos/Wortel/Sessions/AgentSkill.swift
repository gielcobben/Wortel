import CryptoKit
import Foundation

/// The skill that tells an agent running in Wortel what the `wortel` command
/// can do (`Resources/wortel-skill.md`), as one file in two places
/// (`Destination`): `~/.claude/skills/wortel/SKILL.md`, which Claude Code
/// reads, and `~/.agents/skills/wortel/SKILL.md`, the shared folder Codex,
/// Pi, OpenCode and others read (`docs/decisions.md`, 2026-12-04).
///
/// A skill rather than a page in CLAUDE.md: only its one-line description is
/// in every conversation, and the rest is read when it is needed.
///
/// Each copy is written once the person has said yes to it (the welcome's
/// Install, or the popover's Setup row), and again with each update for as
/// long as the file is exactly what Wortel last wrote. Edited, it is the
/// person's and is left alone. Deleted after Wortel wrote it, it stays
/// deleted. A copy on a data folder of its own (`WORTEL_DATA_DIR`, or a Debug
/// build's `Wortel Dev`) never writes it: the installed app's is left alone.
///
/// Installs from before the welcome never said yes to Claude Code's copy: it
/// went in at launch when `~/.claude` existed. For them an unanswered Claude
/// Code copy still counts as a yes, as long as `~/.claude` is there, so
/// nothing they have changes. The shared copy is only ever written on a yes.
enum AgentSkill {
    enum Destination: CaseIterable {
        /// `~/.claude/skills/wortel`, for Claude Code.
        case claude
        /// `~/.agents/skills/wortel`, for every agent that reads the shared
        /// folder.
        case agents

        /// The agent's own folder in the home folder.
        var root: String {
            switch self {
            case .claude: return ".claude"
            case .agents: return ".agents"
            }
        }

        /// Where the skill goes, from the home folder.
        var path: String { "\(root)/skills/wortel/SKILL.md" }

        /// The digest of the last file Wortel wrote here. Claude Code's key is
        /// the one the skill always had, so an install from before the shared
        /// copy keeps its record.
        var writtenKey: String {
            switch self {
            case .claude: return "agentSkill.writtenDigest"
            case .agents: return "agentSkill.agents.writtenDigest"
            }
        }

        /// The person's answer: true for yes, false for no, absent for never
        /// asked.
        var allowedKey: String {
            switch self {
            case .claude: return "agentSkill.claude.allowed"
            case .agents: return "agentSkill.agents.allowed"
            }
        }
    }

    enum Action: Equatable {
        case install
        case update
        /// Already what Wortel ships, but not recorded as written by it
        /// (`~/.claude` synced from another Mac, defaults reset): recorded
        /// now, so the next update still reaches it.
        case adopt
        case leave
    }

    /// What to do, from whether this copy is wanted, what is on disk and what
    /// Wortel last wrote there. `written` is the digest of the last file
    /// Wortel wrote, nil if it never has.
    static func decide(wanted: Bool, onDisk: Data?, bundled: Data, written: String?) -> Action {
        guard wanted else { return .leave }
        guard let onDisk else { return written == nil ? .install : .leave }
        if onDisk == bundled { return written == digest(bundled) ? .leave : .adopt }
        // Untouched since Wortel wrote it: Wortel's to bring up to date.
        return digest(onDisk) == written ? .update : .leave
    }

    /// Whether a copy is wanted. `allowed` is the person's answer (nil when
    /// never asked); `rootExists` is whether the agent's own folder is there.
    /// A yes writes it whether or not the agent is on the Mac yet. Never asked
    /// is a yes only for Claude Code's copy on a Mac that has Claude Code:
    /// what every install before the welcome was given.
    static func wanted(_ destination: Destination, allowed: Bool?, rootExists: Bool) -> Bool {
        if let allowed { return allowed }
        return destination == .claude && rootExists
    }

    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Whether Wortel may write the skill at all: not from a copy on a data
    /// folder of its own.
    static var applies: Bool { DataDirectory.custom == nil }

    static func file(_ destination: Destination,
                     home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        home.appendingPathComponent(destination.path)
    }

    static func allowed(_ destination: Destination, defaults: UserDefaults = .standard) -> Bool? {
        defaults.object(forKey: destination.allowedKey) as? Bool
    }

    /// Whether this copy is on disk now, whoever wrote it.
    static func isInstalled(_ destination: Destination,
                            home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        FileManager.default.fileExists(atPath: file(destination, home: home).path)
    }

    /// True when a copy is not on disk and was either not said yes to, or was
    /// and the write failed (nothing recorded as written): what the welcome's
    /// skill page and the popover's Setup row offer. A copy written and then
    /// deleted stays deleted.
    static func isOffered(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                          defaults: UserDefaults = .standard) -> Bool {
        guard applies else { return false }
        return Destination.allCases.contains { destination in
            !isInstalled(destination, home: home)
                && (allowed(destination, defaults: defaults) != true
                    || defaults.string(forKey: destination.writtenKey) == nil)
        }
    }

    /// The person said yes (or no) to both copies. A yes writes them now.
    /// Returns false when a file could not be written.
    @discardableResult
    static func answer(_ yes: Bool, home: URL = FileManager.default.homeDirectoryForCurrentUser,
                       defaults: UserDefaults = .standard) -> Bool {
        for destination in Destination.allCases {
            defaults.set(yes, forKey: destination.allowedKey)
            // A yes is a yes to the file as it ships, so one deleted earlier
            // comes back: the record of having written it once is let go.
            if yes, !isInstalled(destination, home: home) {
                defaults.removeObject(forKey: destination.writtenKey)
            }
        }
        return yes ? sync(home: home, defaults: defaults) : true
    }

    /// The skill as this build ships it. A Debug build adds the section on
    /// voice calls (`Resources/wortel-skill-voice.md`), which a release
    /// doesn't carry, as it doesn't carry the call.
    static func bundled(in bundle: Bundle = .main) -> Data? {
        guard let url = bundle.url(forResource: "wortel-skill", withExtension: "md"),
              let skill = try? Data(contentsOf: url) else { return nil }
        #if DEBUG
        if let voice = bundle.url(forResource: "wortel-skill-voice", withExtension: "md"),
           let section = try? String(contentsOf: voice, encoding: .utf8),
           let text = String(data: skill, encoding: .utf8) {
            return Data(withVoiceCall(text, section: section).utf8)
        }
        #endif
        return skill
    }

    /// What the description gains with the voice section: the description is
    /// the only part of a skill in every conversation, so it is what makes an
    /// agent read the section when a message comes from a call. No colon and
    /// space in it: the description is a plain YAML value.
    static let voiceCallTrigger =
        ", or when a message says it comes from the voice call (a Wortel voice call is driving this session)"

    /// The skill with the section on voice calls at its end and the
    /// description saying when to read it. A skill whose description is not
    /// where it is expected gets the section alone.
    static func withVoiceCall(_ skill: String, section: String) -> String {
        var lines = skill.components(separatedBy: "\n")
        if let at = lines.firstIndex(where: { $0.hasPrefix("description: ") }),
           !lines[at].contains(voiceCallTrigger) {
            var line = lines[at]
            let stop = line.hasSuffix(".")
            if stop { line.removeLast() }
            lines[at] = line + voiceCallTrigger + (stop ? "." : "")
        }
        var text = lines.joined(separator: "\n")
        while text.hasSuffix("\n") { text.removeLast() }
        return text + "\n\n" + section.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    }

    /// Install or update each copy that is Wortel's to. Off the main thread at
    /// launch: a few small file reads. Returns false when a write failed.
    @discardableResult
    static func sync(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                     defaults: UserDefaults = .standard) -> Bool {
        guard applies, let bundled = bundled() else { return true }
        var ok = true
        for destination in Destination.allCases {
            let root = home.appendingPathComponent(destination.root, isDirectory: true)
            var isDirectory: ObjCBool = false
            let rootExists = FileManager.default.fileExists(atPath: root.path, isDirectory: &isDirectory)
                && isDirectory.boolValue
            let file = file(destination, home: home)
            let action = decide(
                wanted: wanted(destination, allowed: allowed(destination, defaults: defaults),
                               rootExists: rootExists),
                onDisk: try? Data(contentsOf: file), bundled: bundled,
                written: defaults.string(forKey: destination.writtenKey))
            switch action {
            case .leave: continue
            case .adopt:
                defaults.set(digest(bundled), forKey: destination.writtenKey)
                continue
            case .install, .update: break
            }
            do {
                try FileManager.default.createDirectory(
                    at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try bundled.write(to: file, options: .atomic)
                defaults.set(digest(bundled), forKey: destination.writtenKey)
            } catch {
                ok = false
                NSLog("wortel: couldn't write the skill to %@: %@", file.path, error.localizedDescription)
            }
        }
        return ok
    }
}
