import XCTest

/// What a voice call reads of Codex's rollout and Pi's session file. The
/// lines are written by hand in the shapes Codex 0.174.0 and Pi 0.82.1
/// write (read 2026-12-12); no real conversation is in them.
final class VoiceAgentReadingTests: XCTestCase {

    private func lines(_ objects: [[String: Any]]) -> Data {
        objects.map { String(data: try! JSONSerialization.data(withJSONObject: $0), encoding: .utf8)! }
            .joined(separator: "\n").data(using: .utf8)!
    }

    // MARK: - Codex

    private func codex(_ type: String, _ payload: [String: Any], at second: Int = 0) -> [String: Any] {
        ["timestamp": String(format: "2026-12-12T10:00:%02d.000Z", second), "type": type, "payload": payload]
    }

    private func codexUser(_ text: String, at second: Int = 0) -> [String: Any] {
        codex("response_item", ["type": "message", "role": "user",
                                "content": [["type": "input_text", "text": text]]], at: second)
    }

    private func codexSays(_ text: String, phase: String = "final_answer", at second: Int = 0) -> [String: Any] {
        codex("response_item", ["type": "message", "role": "assistant", "phase": phase,
                                "content": [["type": "output_text", "text": text]]], at: second)
    }

    private let codexTurn: [[String: Any]] = [
        ["timestamp": "2026-12-12T10:00:00.000Z", "type": "session_meta",
         "payload": ["id": "019a", "cwd": "/tmp/project", "cli_version": "0.174.0", "originator": "codex-tui"]],
        ["timestamp": "2026-12-12T10:00:00.000Z", "type": "response_item",
         "payload": ["type": "message", "role": "developer", "content": [["type": "input_text", "text": "<permissions instructions>"]]]],
        ["timestamp": "2026-12-12T10:00:00.000Z", "type": "response_item",
         "payload": ["type": "message", "role": "user",
                     "content": [["type": "input_text", "text": "# AGENTS.md instructions for /tmp/project\n\nBe brief."],
                                 ["type": "input_text", "text": "<environment_context>\n  <cwd>/tmp/project</cwd>\n</environment_context>"]]]],
    ]

    /// The whole answer, not a banner's summary of it.
    func testCodexsLastAnswerIsWhole() {
        let long = String(repeating: "All tests pass. ", count: 40)
        let data = lines(codexTurn + [
            codex("event_msg", ["type": "task_started"], at: 1),
            codexUser("Run the tests", at: 1),
            codexSays("Running them now.", phase: "commentary", at: 2),
            codexSays(long, at: 9),
            codex("event_msg", ["type": "task_complete", "last_agent_message": long], at: 9),
        ])
        XCTAssertEqual(VoiceText.lastCodexMessage(data), long.trimmingCharacters(in: .whitespaces))
        // Mid-turn, what it said last.
        let working = lines(codexTurn + [codexUser("Run the tests", at: 1), codexSays("Running them now.", phase: "commentary", at: 2)])
        XCTAssertEqual(VoiceText.lastCodexMessage(working), "Running them now.")
        XCTAssertNil(VoiceText.lastCodexMessage(lines(codexTurn)))
    }

    /// Its step and its words this turn, from what Codex writes as it goes.
    func testCodexsActivityThisTurn() {
        let data = lines(codexTurn + [
            codexSays("An old answer.", at: 1),
            codex("event_msg", ["type": "task_complete", "last_agent_message": "An old answer."], at: 1),
            codex("event_msg", ["type": "task_started"], at: 2),
            codexUser("Fix the parser", at: 2),
            codexSays("Looking at the parser first.", phase: "commentary", at: 3),
            codex("response_item", ["type": "custom_tool_call", "name": "exec", "call_id": "c1", "input": "sed -n 1,80p Parser.swift"], at: 4),
            codex("event_msg", ["type": "item_completed",
                                "item": ["type": "CommandExecution", "command": ["sed", "-n", "1,80p", "Parser.swift"],
                                         "parsed_cmd": [["type": "read", "cmd": "sed -n 1,80p Parser.swift", "name": "Parser.swift",
                                                         "path": "/tmp/project/Parser.swift"]]]], at: 5),
        ])
        var activity = VoiceText.codexActivity(data)
        XCTAssertEqual(activity.lastStep, "reading Parser.swift")
        XCTAssertEqual(activity.messageThisTurn, "Looking at the parser first.")
        XCTAssertNotNil(activity.lastEntryAt)

        // A call still running is said by its tool; an edit names its file.
        let running = lines(codexTurn + [codexUser("Fix it", at: 2),
                                         codex("response_item", ["type": "function_call", "name": "exec_command", "arguments": "{}"], at: 3)])
        XCTAssertEqual(VoiceText.codexActivity(running).lastStep, "running a command")
        let edit = lines(codexTurn + [codexUser("Fix it", at: 2),
                                      codex("event_msg", ["type": "item_completed",
                                                          "item": ["type": "FileChange", "changes": ["/tmp/project/Parser.swift": ["unified_diff": ""]]]], at: 3)])
        XCTAssertEqual(VoiceText.codexActivity(edit).lastStep, "editing Parser.swift")

        // Nothing said yet this turn: the last turn's answer is not it.
        activity = VoiceText.codexActivity(lines(codexTurn + [codexSays("An old answer.", at: 1),
                                                              codex("event_msg", ["type": "task_started"], at: 2),
                                                              codexUser("Again", at: 2)]))
        XCTAssertNil(activity.messageThisTurn)
    }

    /// The conversation: the user's prompts and Codex's words, a turn's
    /// pieces joined, without Codex's own notes, its developer messages or
    /// its commands.
    func testCodexsConversation() {
        let data = lines(codexTurn + [
            codexUser("Fix the parser", at: 1),
            codexSays("Looking first.", phase: "commentary", at: 2),
            codex("response_item", ["type": "custom_tool_call", "name": "exec", "input": "ls"], at: 3),
            codexSays("Fixed it.", at: 4),
            codex("response_item", ["type": "message", "role": "user",
                                    "content": [["type": "input_text", "text": "<turn_aborted>\nThe user interrupted.\n</turn_aborted>"]]], at: 5),
            codexUser("Thanks", at: 6),
        ])
        let messages = VoiceText.codexMessages(data)
        XCTAssertEqual(messages.map(\.fromUser), [true, false, true])
        XCTAssertEqual(messages.map(\.text), ["Fix the parser", "Looking first.\n\nFixed it.", "Thanks"])
        XCTAssertNotNil(messages[0].at)
        let read = VoiceText.readSession(messages, query: "parser", last: 6, now: Date(), agent: "Codex")
        XCTAssertTrue(read.contains("Codex"), read)
        XCTAssertTrue(VoiceText.isCodexNote("<user_instructions>x</user_instructions>"))
        XCTAssertFalse(VoiceText.isCodexNote("<b> is a tag I want"))
    }

    // MARK: - Pi

    private func pi(_ role: String, _ content: Any, stop: String? = nil, at second: Int = 0) -> [String: Any] {
        var message: [String: Any] = ["role": role, "content": content, "timestamp": 1_765_000_000_000 + second * 1000]
        if let stop { message["stopReason"] = stop }
        return ["type": "message", "id": "m\(second)", "parentId": NSNull(),
                "timestamp": String(format: "2026-12-12T10:00:%02d.000Z", second), "message": message]
    }

    private let piHeader: [String: Any] = ["type": "session", "version": 3, "id": "s1",
                                           "timestamp": "2026-12-12T10:00:00.000Z", "cwd": "/tmp/project"]

    func testPisLastAnswerIsWhole() {
        let long = String(repeating: "The build is green. ", count: 40).trimmingCharacters(in: .whitespaces)
        let data = lines([piHeader,
                          pi("user", "Build it", at: 1),
                          pi("assistant", [["type": "thinking", "thinking": "hm"], ["type": "text", "text": "Building."],
                                           ["type": "toolCall", "id": "t1", "name": "bash", "arguments": ["command": "make"]]],
                             stop: "toolUse", at: 2),
                          pi("toolResult", [["type": "text", "text": "ok"]], at: 3),
                          pi("assistant", [["type": "text", "text": long]], stop: "stop", at: 4)])
        XCTAssertEqual(VoiceText.lastPiMessage(data), long)
        var failed = pi("assistant", [] as [Any], stop: "error", at: 5)
        var message = failed["message"] as! [String: Any]
        message["errorMessage"] = "No API key"
        failed["message"] = message
        XCTAssertEqual(VoiceText.lastPiMessage(lines([piHeader, pi("user", "Hi", at: 1), failed])),
                       "Pi stopped with an error: No API key")
    }

    /// A turn's end reads only what was written since the turn began: a
    /// file whose last answer is older (the conversation Pi left at a `/new`)
    /// gives nothing, never that answer. The same rule for every agent.
    func testATurnsAnswerIsNeverOlderThanTheTurn() throws {
        let turnBegan = try XCTUnwrap(AgentFiles.date("2026-12-12T10:00:10.000Z"))
        let old = lines([piHeader, pi("user", "Old question", at: 1),
                         pi("assistant", [["type": "text", "text": "The previous answer."]], stop: "stop", at: 2)])
        XCTAssertNil(VoiceText.lastPiMessage(VoiceText.tail(old, since: turnBegan)))
        XCTAssertEqual(VoiceText.lastPiMessage(old), "The previous answer.", "unfiltered, it would have been read")

        let answered = lines([piHeader, pi("user", "Old question", at: 1),
                              pi("assistant", [["type": "text", "text": "The previous answer."]], stop: "stop", at: 2),
                              pi("user", "New question", at: 11),
                              pi("assistant", [["type": "text", "text": "This turn's answer."]], stop: "stop", at: 14)])
        XCTAssertEqual(VoiceText.lastPiMessage(VoiceText.tail(answered, since: turnBegan)), "This turn's answer.")

        // Codex, the same.
        let codexOld = lines(codexTurn + [codexUser("Old", at: 1), codexSays("An old answer.", at: 2),
                                          codex("event_msg", ["type": "task_complete", "last_agent_message": "An old answer."], at: 2)])
        XCTAssertNil(VoiceText.lastCodexMessage(VoiceText.tail(codexOld, since: turnBegan)))
    }

    func testPisActivityThisTurn() {
        let data = lines([piHeader,
                          pi("user", [["type": "text", "text": "Old"]], at: 1),
                          pi("assistant", [["type": "text", "text": "Old answer."]], stop: "stop", at: 2),
                          pi("user", "Tidy the readme", at: 3),
                          pi("assistant", [["type": "text", "text": "Reading it first."],
                                           ["type": "toolCall", "id": "t1", "name": "read", "arguments": ["path": "/tmp/project/README.md"]]],
                             stop: "toolUse", at: 4),
                          pi("toolResult", [["type": "text", "text": "..."]], at: 5),
                          pi("assistant", [["type": "toolCall", "id": "t2", "name": "edit",
                                            "arguments": ["path": "README.md", "oldText": "a", "newText": "b"]]],
                             stop: "toolUse", at: 6)])
        let activity = VoiceText.piActivity(data)
        XCTAssertEqual(activity.lastStep, "editing README.md")
        XCTAssertEqual(activity.messageThisTurn, "Reading it first.")
        XCTAssertNotNil(activity.lastEntryAt)
        let fresh = VoiceText.piActivity(lines([piHeader, pi("assistant", [["type": "text", "text": "Old."]], stop: "stop", at: 1),
                                                pi("user", "Next", at: 2)]))
        XCTAssertNil(fresh.messageThisTurn)
        XCTAssertNil(fresh.lastStep)
    }

    func testPisConversation() {
        let data = lines([piHeader,
                          ["type": "model_change", "id": "x", "parentId": NSNull(), "timestamp": "2026-12-12T10:00:00.000Z",
                           "provider": "p", "modelId": "m"],
                          pi("user", "Tidy the readme", at: 1),
                          pi("assistant", [["type": "text", "text": "Reading it."], ["type": "toolCall", "id": "t", "name": "read",
                                                                                     "arguments": ["path": "README.md"]]],
                             stop: "toolUse", at: 2),
                          pi("toolResult", [["type": "text", "text": "file contents"]], at: 3),
                          pi("assistant", [["type": "text", "text": "Done."]], stop: "stop", at: 4)])
        let messages = VoiceText.piMessages(data)
        XCTAssertEqual(messages.map(\.text), ["Tidy the readme", "Reading it.\n\nDone."])
        XCTAssertEqual(messages.map(\.fromUser), [true, false])
        let read = VoiceText.readSession(messages, query: "", last: 6, now: Date(), agent: "Pi")
        XCTAssertTrue(read.contains("[2] Pi"), read)
    }

    // MARK: - An agent too old for the call

    /// The card's line and the mind's note for a version too old to take
    /// messages; nothing for a current one or one with no reporting.
    func testAnAgentTooOldForTheCallIsSaidSo() throws {
        let line = try XCTUnwrap(VoiceText.outdatedAgentLine(agent: "pi", version: "0.82.1"))
        XCTAssertEqual(line.says, "Pi 0.82.1 can't take messages from a call.")
        XCTAssertEqual(line.button, "Update Pi")
        let note = try XCTUnwrap(VoiceText.outdatedAgentNote(agent: "pi", version: "0.82.1"))
        XCTAssertTrue(note.contains("1.1.0"), note)
        XCTAssertTrue(note.contains("once"), note)
        for text in [line.says, line.button, note] {
            XCTAssertFalse(text.contains("\u{2014}") || text.contains("\u{2013}") || text.contains(" - "), text)
        }
        XCTAssertNil(VoiceText.outdatedAgentLine(agent: "pi", version: "1.10.0"))
        XCTAssertNil(VoiceText.outdatedAgentNote(agent: "pi", version: "1.10.0"))
        XCTAssertNil(VoiceText.outdatedAgentLine(agent: "pi", version: nil))
        XCTAssertNil(VoiceText.outdatedAgentLine(agent: "goose", version: "1.0.0"), "no reporting: typed to, as before")
        XCTAssertEqual(VoiceText.outdatedAgentLine(agent: "claude", version: "2.1.200")?.button, "Update Claude Code")
    }
}
