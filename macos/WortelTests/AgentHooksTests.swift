import XCTest

/// Wortel's Stop hook for Claude Code. The inputs are in the shape Claude
/// Code 2.1.346 gave the hook on 2026-12-12, with every text and path
/// replaced by a placeholder.
final class AgentHooksTests: XCTestCase {

    private let session = UUID(uuidString: "8DA5C5B7-CC44-49B2-8801-CDEE52367949")!

    /// A Stop with a background agent still running, as captured.
    private func stopInput(message: String = "Done.", tasks: [[String: Any]] = []) -> Data {
        try! JSONSerialization.data(withJSONObject: [
            "session_id": "00000000-0000-4000-8000-000000000001",
            "transcript_path": "/tmp/placeholder/transcript.jsonl",
            "cwd": "/tmp/placeholder",
            "hook_event_name": "Stop",
            "stop_hook_active": false,
            "last_assistant_message": message,
            "background_tasks": tasks,
            "prompt_id": "00000000-0000-4000-8000-000000000002",
            "permission_mode": "default",
            "effort": "high",
            "model": "placeholder-model",
            "context_window": ["used": 1],
            "session_crons": [] as [Any],
        ] as [String: Any])
    }

    private let subagent: [String: Any] = ["type": "subagent", "status": "running", "id": "a1",
                                           "agent_type": "general-purpose", "description": "placeholder"]
    private let shell: [String: Any] = ["type": "shell", "status": "running", "id": "b1",
                                        "command": "placeholder", "description": "placeholder"]

    func testAStopSaysItsAnswerAndWhatStillRuns() {
        XCTAssertEqual(AgentHooks.decodeStop(stopInput(tasks: [subagent])), AgentHooks.Stop(message: "Done.", running: 1))
        XCTAssertEqual(AgentHooks.decodeStop(stopInput(tasks: [subagent, shell])), AgentHooks.Stop(message: "Done.", running: 2))
        var finished = shell
        finished["status"] = "completed"
        XCTAssertEqual(AgentHooks.decodeStop(stopInput(tasks: [finished])), AgentHooks.Stop(message: "Done.", running: 0))
        // A self-started turn's Stop (Claude carried on after an agent's
        // message) is the same shape, its work done.
        XCTAssertEqual(AgentHooks.decodeStop(stopInput(message: "  Both agree.\n")), AgentHooks.Stop(message: "Both agree.", running: 0))
        XCTAssertEqual(AgentHooks.decodeStop(stopInput(message: "")), AgentHooks.Stop(message: nil, running: 0))
        // Another event, or half a record, is nothing.
        let other = try! JSONSerialization.data(withJSONObject: ["hook_event_name": "SubagentStop"])
        XCTAssertNil(AgentHooks.decodeStop(other))
        XCTAssertNil(AgentHooks.decodeStop(stopInput().prefix(40)))
    }

    /// A long answer (the hook gives up to 1 MB) is cut as the transcript's
    /// last message is, so the two are the same text and the call tells it
    /// once: by the hook while work runs, then not again at the turn's end
    /// or when the transcript shows it.
    func testALongAnswerIsCutAsTheTranscriptsIs() throws {
        let long = String(repeating: "word ", count: 3000) + "end"
        let hook = try XCTUnwrap(AgentHooks.decodeStop(stopInput(message: long, tasks: [subagent]))?.message)
        XCTAssertEqual(hook, VoiceText.cut(long))
        XCTAssertLessThan(hook.count, long.count)
        let line = try JSONSerialization.data(withJSONObject: [
            "type": "assistant",
            "message": ["role": "assistant", "content": [["type": "text", "text": long]]],
        ] as [String: Any])
        let transcript = try XCTUnwrap(VoiceText.lastClaudeMessage(line + Data("\n".utf8)))
        XCTAssertEqual(hook, transcript)
        // Told by the hook, then neither the transcript nor the turn's end
        // tells it again.
        XCTAssertTrue(VoiceText.tellsHookAnswer(running: 1, message: hook, told: nil))
        XCTAssertFalse(VoiceText.tellsAnswerFound(endedAt: Date(), agents: 1, callSince: Date().addingTimeInterval(-60),
                                                  message: transcript, told: hook))
        XCTAssertFalse(VoiceText.turnDoneUpdate(message: transcript, toldWhileHeld: hook).contains("Its last message"))
        // The other way round: found in the transcript first, the hook's is
        // not told again.
        XCTAssertFalse(VoiceText.tellsHookAnswer(running: 1, message: hook, told: transcript))
    }

    func testARecordNamesItsSessionAndProcess() {
        let parsed = AgentHooks.parseName("stop-\(session.uuidString)-4242.json")
        XCTAssertEqual(parsed?.session, session)
        XCTAssertEqual(parsed?.pid, 4242)
        XCTAssertNil(AgentHooks.parseName(".part-777"))
        XCTAssertNil(AgentHooks.parseName(".taken-stop-\(session.uuidString)-4242.json"))
        // The name an earlier build's hook gave, one per Stop: not read.
        XCTAssertNil(AgentHooks.parseName("stop-\(session.uuidString)-4242-777.json"))
        XCTAssertNil(AgentHooks.parseName("stop-not-a-session-4242.json"))
        XCTAssertNil(AgentHooks.parseName("stop-\(session.uuidString)--1.json"))
        XCTAssertNil(AgentHooks.parseName("stop-\(session.uuidString)-0.json"))
        XCTAssertNil(AgentHooks.parseName("stop-\(session.uuidString)x4242.json"))
        // Believed only from this session's own Claude Code, and each
        // refusal says which check failed.
        let launch = Date()
        let stop = AgentHooks.Stop(message: "Done.", running: 0)
        func refusal(made: TimeInterval = 1, tag: UUID?, isClaude: Bool = true,
                     stop: AgentHooks.Stop? = AgentHooks.Stop(message: "Done.", running: 0)) -> AgentHooks.Refusal? {
            AgentHooks.refusal(session: session, madeAt: launch.addingTimeInterval(made), launchedAt: launch,
                               tag: tag, isClaude: isClaude, stop: stop)
        }
        XCTAssertNil(refusal(tag: session))
        XCTAssertEqual(refusal(made: -5, tag: session), .old)
        XCTAssertEqual(refusal(tag: UUID()), .otherSession)
        XCTAssertEqual(refusal(tag: nil), .notTagged)
        XCTAssertEqual(refusal(tag: session, isClaude: false), .notClaude)
        XCTAssertEqual(refusal(tag: session, stop: nil), .unreadable)
        _ = stop
        for why in [AgentHooks.Refusal.old, .notTagged, .otherSession, .notClaude, .notOwnClaude, .unreadable, .noSession, .otherAgent] {
            XCTAssertFalse(why.rawValue.contains("\u{2014}") || why.rawValue.contains("\u{2013}"))
        }
    }

    /// Only the session's own Claude Code, the one nearest its shell, is
    /// believed: a `claude` started from inside it, or a teammate's,
    /// carries the same session id and entrypoint but is another process.
    /// After a `/clear` or `/resume` it is the same process, still believed.
    func testOnlyTheSessionsOwnClaudeCodeIsBelieved() {
        XCTAssertTrue(AgentHooks.isOwnClaude(pid: 4242, located: .running(4242)))
        XCTAssertFalse(AgentHooks.isOwnClaude(pid: 5151, located: .running(4242)))
        XCTAssertFalse(AgentHooks.isOwnClaude(pid: 4242, located: .gone))
        // A process table that can't be read claims nothing.
        XCTAssertTrue(AgentHooks.isOwnClaude(pid: 4242, located: .unknown))
        // In a table: the shell, its Claude Code, and a `claude` that one
        // started. Both have process files; the nearest is the session's.
        func entry(_ pid: pid_t, _ ppid: pid_t, _ name: String) -> ProcessEntry {
            ProcessEntry(pid: pid, ppid: ppid, pgid: pid, uid: 501, name: name, startedAt: Date())
        }
        let table = [entry(100, 1, "zsh"), entry(4242, 100, "claude"), entry(4300, 4242, "zsh"), entry(5151, 4300, "claude")]
        let located = AgentLiveness.locate(agent: "claude", shellPID: 100, table: table, isTheAgent: { _ in true })
        XCTAssertTrue(AgentHooks.isOwnClaude(pid: 4242, located: located))
        XCTAssertFalse(AgentHooks.isOwnClaude(pid: 5151, located: located))
    }

    func testARecordFromBeforeLaunchIsNotNews() throws {
        let launch = Date()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let old = dir.appendingPathComponent("stop-\(session.uuidString)-4241.json")
        let part = dir.appendingPathComponent(".part-2")
        let taken = dir.appendingPathComponent(".taken-stop-\(session.uuidString)-4240.json")
        let new = dir.appendingPathComponent("stop-\(session.uuidString)-4242.json")
        let other = dir.appendingPathComponent("notes.txt")
        for url in [old, part, taken, new, other] { try Data("{}".utf8).write(to: url) }
        for url in [old, part, taken, other] {
            try FileManager.default.setAttributes([.modificationDate: launch.addingTimeInterval(-60)], ofItemAtPath: url.path)
        }
        try FileManager.default.setAttributes([.modificationDate: launch.addingTimeInterval(1)], ofItemAtPath: new.path)
        AgentHooks.sweep(folder: dir, before: launch)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted(),
                       [new.lastPathComponent, "notes.txt"].sorted())
        AgentHooks.sweep(folder: dir.appendingPathComponent("missing"), before: launch)
        XCTAssertFalse(AgentHooks.isNews(madeAt: launch.addingTimeInterval(-1), launchedAt: launch))
        XCTAssertTrue(AgentHooks.isNews(madeAt: launch.addingTimeInterval(1), launchedAt: launch))
        XCTAssertFalse(AgentHooks.isNews(madeAt: nil, launchedAt: launch))
    }

    /// The shell gets Wortel's folder alone: what the app inherited is a
    /// leftover of the shell that launched it, and is scrubbed at launch.
    func testTheShellGetsThePluginAlone() {
        XCTAssertEqual(AgentHooks.environment(plugin: "/w/p"), ["CLAUDE_CODE_PLUGIN_DIRS": "/w/p"])
        let changes = InheritedEnvironment.scrub(["CLAUDE_CODE_PLUGIN_DIRS": "/another/wortel/agent-plugin/wortel"],
                                                 temporaryDirectory: "/var/folders/x/T/")
        XCTAssertTrue(changes.removed.contains("CLAUDE_CODE_PLUGIN_DIRS"))
    }

    func testThePluginRegistersStopAlone() throws {
        let files = AgentHooks.pluginFiles(records: "/tmp/it's here")
        let hooks = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(files["hooks/hooks.json"]!.utf8)) as? [String: Any])
        XCTAssertEqual((hooks["hooks"] as? [String: Any])?.keys.sorted(), ["Stop"])
        let plugin = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(files[".claude-plugin/plugin.json"]!.utf8)) as? [String: Any])
        XCTAssertEqual(plugin["name"] as? String, "wortel")
        let script = files["hooks/stop.sh"]!
        XCTAssertTrue(script.contains("d='/tmp/it'\\''s here'"), script)
        XCTAssertFalse(script.contains("echo") || script.contains("printf"))
    }

    /// The script itself, run as Claude Code runs it.
    func testTheScriptLeavesARecordAndNothingElse() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let records = dir.appendingPathComponent("agent-hooks")
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertTrue(AgentHooks.install(plugin: dir.appendingPathComponent("plugin"), records: records))
        let script = dir.appendingPathComponent("plugin/hooks/stop.sh")
        let input = stopInput(tasks: [subagent])

        func run(_ environment: [String: String], feeding: Data? = nil) throws -> (status: Int32, output: Data) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = [script.path]
            process.environment = environment
            let stdin = Pipe(), stdout = Pipe()
            process.standardInput = stdin
            process.standardOutput = stdout
            process.standardError = stdout
            try process.run()
            stdin.fileHandleForWriting.write(feeding ?? input)
            try stdin.fileHandleForWriting.close()
            process.waitUntilExit()
            return (process.terminationStatus, stdout.fileHandleForReading.readDataToEndOfFile())
        }
        let mine = ["WORTEL_SESSION_ID": session.uuidString, "CLAUDE_CODE_ENTRYPOINT": "cli", "CLAUDE_PID": "4242"]
        // No call and no call-back on: nothing written.
        var result = try run(mine)
        XCTAssertEqual(result.status, 0)
        XCTAssertTrue(result.output.isEmpty)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: records.path), [])
        AgentHooks.listen(true, records: records)
        result = try run(mine)
        XCTAssertEqual(result.status, 0)
        XCTAssertTrue(result.output.isEmpty)
        var names = try FileManager.default.contentsOfDirectory(atPath: records.path)
            .filter { $0 != AgentHooks.listeningFlag }
        XCTAssertEqual(names.count, 1)
        XCTAssertEqual(AgentHooks.parseName(names[0])?.pid, 4242)
        XCTAssertEqual(try Data(contentsOf: records.appendingPathComponent(names[0])), input)

        // The next Stop of the same Claude Code, with nothing reading the
        // folder (the installed app has no inbox): the record is replaced,
        // never a second one.
        let later = stopInput(message: "Later.")
        result = try run(mine, feeding: later)
        XCTAssertEqual(result.status, 0)
        names = try FileManager.default.contentsOfDirectory(atPath: records.path)
            .filter { $0 != AgentHooks.listeningFlag }
        XCTAssertEqual(names.count, 1)
        XCTAssertEqual(try Data(contentsOf: records.appendingPathComponent(names[0])), later)
        result = try run(mine)

        // A nested `claude -p`, a shell outside Wortel: nothing.
        var nested = mine
        nested["CLAUDE_CODE_ENTRYPOINT"] = "sdk-cli"
        result = try run(nested)
        XCTAssertEqual(result.status, 0)
        result = try run(["CLAUDE_CODE_ENTRYPOINT": "cli", "CLAUDE_PID": "4242"])
        XCTAssertEqual(result.status, 0)
        names = try FileManager.default.contentsOfDirectory(atPath: records.path)
            .filter { $0 != AgentHooks.listeningFlag }
        XCTAssertEqual(names.count, 1)

        // The call over: the next Stop writes nothing, and the record of
        // before stays for the inbox to clear.
        AgentHooks.listen(false, records: records)
        XCTAssertFalse(FileManager.default.fileExists(atPath: records.appendingPathComponent(AgentHooks.listeningFlag).path))
        result = try run(mine, feeding: stopInput(message: "Unheard."))
        XCTAssertEqual(result.status, 0)
        names = try FileManager.default.contentsOfDirectory(atPath: records.path)
        XCTAssertEqual(names.count, 1)
        XCTAssertEqual(try Data(contentsOf: records.appendingPathComponent(names[0])), input)

        // A flag left behind is gone after the next launch's install.
        AgentHooks.listen(true, records: records)
        XCTAssertTrue(AgentHooks.install(plugin: dir.appendingPathComponent("plugin"), records: records))
        XCTAssertFalse(FileManager.default.fileExists(atPath: records.appendingPathComponent(AgentHooks.listeningFlag).path))

        // The folder gone: still nothing said, still 0.
        try FileManager.default.removeItem(at: records)
        result = try run(mine)
        XCTAssertEqual(result.status, 0)
        XCTAssertTrue(result.output.isEmpty)
    }

    /// Written again only when it differs.
    func testInstallLeavesAnUnchangedPluginAlone() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let plugin = dir.appendingPathComponent("plugin")
        XCTAssertTrue(AgentHooks.install(plugin: plugin, records: dir.appendingPathComponent("r")))
        let script = plugin.appendingPathComponent("hooks/stop.sh")
        let before = try FileManager.default.attributesOfItem(atPath: script.path)[.modificationDate] as? Date
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000)], ofItemAtPath: script.path)
        XCTAssertTrue(AgentHooks.install(plugin: plugin, records: dir.appendingPathComponent("r")))
        let after = try FileManager.default.attributesOfItem(atPath: script.path)[.modificationDate] as? Date
        XCTAssertNotNil(before)
        XCTAssertEqual(after, Date(timeIntervalSince1970: 1_000))
    }
}
