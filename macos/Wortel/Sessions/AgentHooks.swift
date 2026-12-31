import Foundation

/// Claude Code's Stop hook, installed for the voice call (on macOS 26, where
/// the call runs): the one signal Claude Code documents for "the answer is written",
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
    /// A record's file name: `stop-<Wortel session>-<Claude pid>.json`, one
    /// for each Claude Code process, which its next Stop overwrites. Nothing
    /// piles up while no inbox reads them: shells a Debug build made live on
    /// in the keeper with the hook, and the installed app, which shares this
    /// Mac's data folder, has no inbox; a file per Stop kept every answer's
    /// text on disk until the next Debug launch (2026-12-13 review).
    static let recordPrefix = "stop-"
    /// What the inbox renames a record to before reading it, so a Stop
    /// that overwrites it meanwhile is a new file, never deleted unread.
    static let takenPrefix = ".taken-"
    /// The most of the hook's input a record keeps: a longer one is cut,
    /// fails to parse and is dropped.
    static let recordLimit = 1 << 20

    static var pluginFolder: URL { DataDirectory.file("agent-plugin").appendingPathComponent(pluginName, isDirectory: true) }
    static var recordsFolder: URL { DataDirectory.file("agent-hooks") }

    // MARK: The plugin

    /// The hook is one command line, not `command` with `args`: a Claude
    /// Code from before hooks took `args` would run a bare `/bin/sh`, whose
    /// stdin is the hook's JSON, the agent's own words in it (review of
    /// 2026-12-30; none that also loads plugin folders is known).
    ///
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
                            "command": "/bin/sh \\"${CLAUDE_PLUGIN_ROOT}/hooks/stop.sh\\""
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
        d=\(shellQuoted(records))
        [ -e "$d/\(listeningFlag)" ] || exit 0
        [ -n "$WORTEL_SESSION_ID" ] || exit 0
        [ "$CLAUDE_CODE_ENTRYPOINT" = cli ] || exit 0
        case $WORTEL_SESSION_ID in *[!0-9A-Fa-f-]*) exit 0 ;; esac
        case $CLAUDE_PID in '' | *[!0-9]*) exit 0 ;; esac
        t="$d/.part-$$"
        head -c \(recordLimit) > "$t" || { rm -f "$t"; exit 0; }
        mv -f "$t" "$d/\(recordPrefix)$WORTEL_SESSION_ID-$CLAUDE_PID.json" || rm -f "$t"
        exit 0

        """
    }

    /// The file in the records folder that says a call or a call-back is
    /// on. Without it the script exits before reading anything, so no
    /// answer is written while nothing would read it (the review of
    /// 2026-12-14: until then every Claude Code in a Wortel shell left its
    /// last answer in `agent-hooks/` at every Stop). Set by `listen`,
    /// removed at launch.
    static let listeningFlag = "listening"

    /// Whether the hook writes its records: on while a call or a call-back
    /// is on (`AppDelegate`, on every `VoiceCallNotice.changed`). Only a
    /// change touches the disk.
    static func listen(_ on: Bool, records: URL = recordsFolder) {
        let flag = records.appendingPathComponent(listeningFlag)
        let fm = FileManager.default
        if on {
            if !fm.fileExists(atPath: flag.path) { fm.createFile(atPath: flag.path, contents: nil) }
        } else if fm.fileExists(atPath: flag.path) {
            try? fm.removeItem(at: flag)
        }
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
        // No call is on at launch: a flag left by a crash would keep every
        // hook writing.
        listen(false, records: records)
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

    /// Whether the plugin was installed at this launch (`install`).
    nonisolated(unsafe) static var installed = false

    static func forNewShell() -> [String: String] {
        guard installed else { return [:] }
        return environment(plugin: pluginFolder.path)
    }

    // MARK: A record

    /// A record's name: the Wortel session and the Claude process it came
    /// from. Nil for anything else in the folder (a part being written).
    static func parseName(_ name: String) -> (session: UUID, pid: pid_t)? {
        guard name.hasPrefix(recordPrefix), name.hasSuffix(".json") else { return nil }
        let body = name.dropFirst(recordPrefix.count).dropLast(".json".count)
        // A UUID is 36 characters, then -<pid>.
        guard body.count > 37, body.dropFirst(36).first == "-",
              let session = UUID(uuidString: String(body.prefix(36))),
              let pid = pid_t(body.dropFirst(37)), pid > 0 else { return nil }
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
        // Trimmed and cut as the transcript's last message is
        // (`VoiceText.lastClaudeMessage`): the call tells the same answer
        // once by comparing the two, and a message of up to 1 MB told
        // whole would never equal the cut one, so it was told twice.
        let message = (object["last_assistant_message"] as? String)
            .map { VoiceText.cut($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        let running = (object["background_tasks"] as? [[String: Any]] ?? [])
            .filter { ($0["status"] as? String) == "running" }.count
        return Stop(message: message?.isEmpty == false ? message : nil, running: running)
    }

    /// Records left from before this launch, deleted unread, and parts a
    /// killed hook or a killed read left behind.
    static func sweep(folder: URL, before: Date) {
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names where name.hasPrefix(recordPrefix) || name.hasPrefix(".part-") || name.hasPrefix(takenPrefix) {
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
        case notOwnClaude = "its process is not the session's own Claude Code"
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

    /// Whether the record's process is the session's own Claude Code: the
    /// one nearest its shell with a process file (`AgentLiveness.locate`),
    /// not a `claude` started from inside it or a teammate's, which inherit
    /// the session's id and Claude Code's `cli` entrypoint. By pid, not by
    /// the record's `session_id`: a `/clear` or `/resume` changes the
    /// conversation and keeps the process, and the session learns its new
    /// conversation only at a turn's edge, as the Stop comes. A process
    /// table that can't be read claims nothing; the checks made off main
    /// stand.
    static func isOwnClaude(pid: pid_t, located: AgentLiveness.Located) -> Bool {
        switch located {
        case .running(let own): own == pid
        case .gone: false
        case .unknown: true
        }
    }

    /// Whether a record is news: made since this launch. One left from
    /// before is the state of a turn long told, never an event.
    static func isNews(madeAt: Date?, launchedAt: Date) -> Bool {
        guard let madeAt else { return false }
        return madeAt >= launchedAt
    }
}
