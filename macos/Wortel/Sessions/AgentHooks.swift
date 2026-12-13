import Foundation

/// Claude Code's Stop hook, installed for the voice call (Debug builds, for
/// now): the one signal Claude Code documents for "the answer is written",
/// background work or not (https://code.claude.com/docs/en/hooks.md#stop-input).
///
/// A plugin of Wortel's, written by the app into its data folder and loaded
/// only by a Claude Code started in a Wortel shell, through
/// `CLAUDE_CODE_PLUGIN_DIRS` (`forNewShell`; a person's own export of it
/// in an rc file wins, and that session falls back to the transcript). Nothing is written into `~/.claude`, and a Claude Code
/// started anywhere else never sees it. Its one hook, `Stop`, is a `sh`
/// script that hands Claude Code's input to the app as a file in
/// `agent-hooks/` and prints nothing (`stopScript`); `AgentHookInbox` reads
/// it. OSC 7501 stays the only authority on busy, needs-you and done: a
/// hook record only tells a voice call and an armed callback that an answer
/// was written.
///
/// What was measured on Claude Code 2.1.346 (2026-12-12): `Stop` fires when
/// the answer is written, also while background work runs, and again when
/// Claude carries on by itself and finishes. Its input has `session_id`,
/// `transcript_path`, `cwd`, `last_assistant_message` (the transcript's last
/// answer, 18 of 18), `background_tasks` (`type` subagent or shell, and
/// `status`) and `stop_hook_active`. The turn, and Claude Code's own `done`,
/// wait for the hook, so it must cost milliseconds; a timeout leaves a line
/// in the conversation. No hook runs before the folder is trusted. A nested
/// `claude -p` loads the plugin too, with `CLAUDE_CODE_ENTRYPOINT` `sdk-cli`
/// (the session's own is `cli`), and `CLAUDE_PID` is the Claude process
/// that runs the hook. If the plugin's folder went away under a running
/// session every turn would say "hook failed", so it lives in the data
/// folder, never in the app bundle.
enum AgentHooks {
    /// Claude Code's variable for extra plugin folders, `:`-separated.
    static let pluginDirsVariable = "CLAUDE_CODE_PLUGIN_DIRS"
    static let pluginName = "wortel"
    /// A record's file name: `stop-<Wortel session>-<Claude pid>-<shell pid>.json`.
    static let recordPrefix = "stop-"
    /// The most of the hook's input a record keeps: a longer one is cut,
    /// fails to parse and is dropped.
    static let recordLimit = 1 << 20

    static var pluginFolder: URL { DataDirectory.file("agent-plugin").appendingPathComponent(pluginName, isDirectory: true) }
    static var recordsFolder: URL { DataDirectory.file("agent-hooks") }

    // MARK: The plugin

    /// The plugin's files, by their path inside its folder. `records` is
    /// where the script leaves its files, written into the script quoted.
    static func pluginFiles(records: String) -> [String: String] {
        [
            ".claude-plugin/plugin.json": """
                {
                  "name": "\(pluginName)",
                  "version": "1.0.0",
                  "description": "Tells Wortel when Claude Code has written an answer, for its voice call."
                }

                """,
            "hooks/hooks.json": """
                {
                  "description": "Wortel: an answer is written",
                  "hooks": {
                    "Stop": [
                      {
                        "hooks": [
                          {
                            "type": "command",
                            "command": "/bin/sh",
                            "args": ["${CLAUDE_PLUGIN_ROOT}/hooks/stop.sh"]
                          }
                        ]
                      }
                    ]
                  }
                }

                """,
            "hooks/stop.sh": stopScript(records: records),
        ]
    }

    /// The hook: in a Wortel shell's own Claude Code (`cli`, not a nested
    /// `claude -p`), Claude Code's input goes to a file the app picks up,
    /// renamed into place whole so the app never reads half of one. Prints
    /// nothing (a hook's output can reach the model) and exits 0 whatever
    /// happens, so a missing folder or a full disk never shows in the
    /// conversation. Built-ins and `head` and `mv` only.
    static func stopScript(records: String) -> String {
        """
        #!/bin/sh
        # Wortel's Stop hook, written by Wortel: hands Claude Code's input to
        # the app as a file. Prints nothing, always exits 0.
        exec >/dev/null 2>&1
        [ -n "$WORTEL_SESSION_ID" ] || exit 0
        [ "$CLAUDE_CODE_ENTRYPOINT" = cli ] || exit 0
        case $WORTEL_SESSION_ID in *[!0-9A-Fa-f-]*) exit 0 ;; esac
        case $CLAUDE_PID in '' | *[!0-9]*) exit 0 ;; esac
        d=\(shellQuoted(records))
        [ -d "$d" ] || exit 0
        t="$d/.part-$$"
        head -c \(recordLimit) > "$t" || { rm -f "$t"; exit 0; }
        mv -f "$t" "$d/\(recordPrefix)$WORTEL_SESSION_ID-$CLAUDE_PID-$$.json" || rm -f "$t"
        exit 0

        """
    }

    static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Writes the plugin and makes the records folder, at launch. A file is
    /// written only when its content differs, so a running Claude Code never
    /// sees its hook change under it for nothing. Errors are logged by the
    /// caller as fixed words; the shells then simply get no hook.
    @discardableResult
    static func install(plugin: URL = pluginFolder, records: URL = recordsFolder) -> Bool {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: records, withIntermediateDirectories: true)
            for (path, text) in pluginFiles(records: records.path) {
                let url = plugin.appendingPathComponent(path)
                let data = Data(text.utf8)
                if (try? Data(contentsOf: url)) == data { continue }
                try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: url, options: .atomic)
            }
            return true
        } catch {
            return false
        }
    }

    // MARK: The shell

    /// What a new shell gets: Wortel's plugin folder, alone.
    ///
    /// Nothing the app inherited is kept: `InheritedEnvironment` scrubs every
    /// `CLAUDE_CODE_` variable at launch, this one included, and it is right
    /// to. What the app inherits comes from the shell that launched it, not
    /// from the person's settings: launched from a Wortel shell (how it is
    /// built and tried), that is another Wortel's plugin folder, a test
    /// copy's or the installed app's, whose hook would then run in every
    /// shell here. A person's own `export CLAUDE_CODE_PLUGIN_DIRS=...` in an
    /// rc file is not lost by the scrub, since the login shell sets it again,
    /// but it then replaces this value: that session's Claude Code has no
    /// Wortel hook, and the voice call falls back to hearing the transcript
    /// (`VoiceTranscriptWatch`), saying so in the log. Adding Wortel's folder
    /// after the rc files have run, from the shell integration, is the open
    /// item for the phase that reaches everyone (`docs/agent-signals.md`).
    static func environment(plugin: String) -> [String: String] {
        [pluginDirsVariable: plugin]
    }

    #if DEBUG
    /// Whether the plugin was installed at this launch (`install`).
    nonisolated(unsafe) static var installed = false
    #endif

    static func forNewShell() -> [String: String] {
        #if DEBUG
        guard installed else { return [:] }
        return environment(plugin: pluginFolder.path)
        #else
        return [:]
        #endif
    }

    // MARK: A record

    /// A record's name: the Wortel session and the Claude process it came
    /// from. Nil for anything else in the folder (a part being written).
    static func parseName(_ name: String) -> (session: UUID, pid: pid_t)? {
        guard name.hasPrefix(recordPrefix), name.hasSuffix(".json") else { return nil }
        let body = name.dropFirst(recordPrefix.count).dropLast(".json".count)
        // A UUID is 36 characters, then -<pid>-<shell pid>.
        guard body.count > 37, let session = UUID(uuidString: String(body.prefix(36))) else { return nil }
        let rest = body.dropFirst(37).split(separator: "-", omittingEmptySubsequences: false)
        guard rest.count == 2, let pid = pid_t(rest[0]), pid > 0, Int(rest[1]) != nil else { return nil }
        return (session, pid)
    }

    /// What a Stop says, decoded from only the fields used: the answer and
    /// how many pieces of background work still run.
    struct Stop: Equatable {
        var message: String?
        var running: Int
    }

    static func decodeStop(_ data: Data) -> Stop? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (object["hook_event_name"] as? String) == "Stop" else { return nil }
        let message = (object["last_assistant_message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let running = (object["background_tasks"] as? [[String: Any]] ?? [])
            .filter { ($0["status"] as? String) == "running" }.count
        return Stop(message: message?.isEmpty == false ? message : nil, running: running)
    }

    /// Records left from before this launch, deleted unread, and parts a
    /// killed hook left half written.
    static func sweep(folder: URL, before: Date) {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names where name.hasPrefix(recordPrefix) || name.hasPrefix(".part-") {
            let url = folder.appendingPathComponent(name)
            let made = (try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
            if !isNews(madeAt: made, launchedAt: before) { try? fm.removeItem(at: url) }
        }
    }

    /// Why a record was read and dropped, in fixed words for the log: a
    /// record lost is then told from one never written.
    enum Refusal: String, Equatable {
        case old = "made before this launch"
        case notTagged = "its process carries no Wortel session"
        case otherSession = "its process belongs to another session"
        case notClaude = "its process is not a Claude Code with a process file"
        case unreadable = "not a Stop Wortel can read"
        case noSession = "its session is gone"
        case otherAgent = "its session is not running Claude Code"
    }

    /// The checks made off main, in order: news, then whose process, then
    /// what it says. Nil when the record is believed so far.
    static func refusal(session: UUID, madeAt: Date?, launchedAt: Date, tag: UUID?, isClaude: Bool,
                        stop: Stop?) -> Refusal? {
        guard isNews(madeAt: madeAt, launchedAt: launchedAt) else { return .old }
        guard let tag else { return .notTagged }
        guard tag == session else { return .otherSession }
        guard isClaude else { return .notClaude }
        guard stop != nil else { return .unreadable }
        return nil
    }

    /// Whether a record is news: made since this launch. One left from
    /// before is the state of a turn long told, never an event.
    static func isNews(madeAt: Date?, launchedAt: Date) -> Bool {
        guard let madeAt else { return false }
        return madeAt >= launchedAt
    }
}
