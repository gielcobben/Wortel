import XCTest

/// Each engine's output, read as the one stream of events the call knows
/// (`VoiceMindEvent`). The Pi and Codex fixtures are recorded output
/// (2026-12-14, Pi 1.10.0 and Codex 0.174.0, a turn with a tool call and
/// one stopped after its first words), with long fields cut. A miss here is
/// a reply heard as another turn's, a tool call nobody matches, or a call
/// that waits for ever on a turn's end that came.
final class VoiceMindEventsTests: XCTestCase {

    // MARK: Recorded output

    static let pi = #"""
{"type":"response","command":"prompt","success":true,"data":{"disposition":"started"}}
{"type":"agent_start"}
{"type":"message_start","message":{"role":"system"}}
{"type":"message_end","message":{"role":"system"}}
{"type":"message_start","message":{"role":"user"}}
{"type":"message_end","message":{"role":"user"}}
{"type":"message_start","message":{"role":"assistant","stopReason":"pending"}}
{"type":"message_update","assistantMessageEvent":{"type":"text_start","contentIndex":0}}
{"type":"message_update","assistantMessageEvent":{"type":"text_delta","contentIndex":0,"delta":"Let me check the agent status now"}}
{"type":"message_update","assistantMessageEvent":{"type":"text_delta","contentIndex":0,"delta":"."}}
{"type":"message_update","assistantMessageEvent":{"type":"text_end","contentIndex":0,"content":"Let me check the agent status now."}}
{"type":"message_update","assistantMessageEvent":{"type":"toolcall_start","contentIndex":1,"id":"toolu_01Q1EQnvWERyR2H7HFVdHejF","toolName":"mcp__wortel__check_agent"}}
{"type":"message_update","assistantMessageEvent":{"type":"toolcall_delta","contentIndex":1,"delta":""}}
{"type":"message_update","assistantMessageEvent":{"type":"toolcall_end","contentIndex":1,"toolCall":{"type":"toolCall","id":"toolu_01Q1EQnvWERyR2H7HFVdHejF","name":"mcp__wortel__check_agent","arguments":{}}}}
{"type":"message_end","message":{"role":"assistant","stopReason":"toolUse"}}
{"type":"message_start","message":{"role":"toolResult"}}
{"type":"message_end","message":{"role":"toolResult"}}
{"type":"turn_end","message":{"role":"assistant","stopReason":"toolUse"}}
{"type":"message_start","message":{"role":"assistant","stopReason":"pending"}}
{"type":"message_update","assistantMessageEvent":{"type":"text_start","contentIndex":0}}
{"type":"message_update","assistantMessageEvent":{"type":"text_delta","contentIndex":0,"delta":"The"}}
{"type":"message_update","assistantMessageEvent":{"type":"text_delta","contentIndex":0,"delta":" agent"}}
{"type":"message_update","assistantMessageEvent":{"type":"text_delta","contentIndex":0,"delta":" Pi is"}}
{"type":"message_update","assistantMessageEvent":{"type":"text_delta","contentIndex":0,"delta":" idle and its last answer re"}}
{"type":"message_update","assistantMessageEvent":{"type":"text_delta","contentIndex":0,"delta":"ported that all 212 tests"}}
{"type":"message_update","assistantMessageEvent":{"type":"text_delta","contentIndex":0,"delta":" pass."}}
{"type":"message_update","assistantMessageEvent":{"type":"text_end","contentIndex":0,"content":"The agent Pi is idle and its last answer reported that all 212 tests pass."}}
{"type":"message_end","message":{"role":"assistant","stopReason":"stop"}}
{"type":"turn_end","message":{"role":"assistant","stopReason":"stop"}}
{"type":"agent_end","willRetry":false}
{"type":"agent_settled","aborted":false}
{"type":"response","command":"prompt","success":true,"data":{"disposition":"started"}}
{"type":"agent_start"}
{"type":"message_start","message":{"role":"user"}}
{"type":"message_end","message":{"role":"user"}}
{"type":"message_start","message":{"role":"assistant","stopReason":"pending"}}
{"type":"message_update","assistantMessageEvent":{"type":"text_start","contentIndex":1}}
{"type":"message_update","assistantMessageEvent":{"type":"text_delta","contentIndex":1,"delta":"One"}}
{"type":"message_update","assistantMessageEvent":{"type":"text_delta","contentIndex":1,"delta":", two, three, four, five"}}
{"type":"message_update","assistantMessageEvent":{"type":"text_delta","contentIndex":1,"delta":", six, seven, eight"}}
{"type":"message_update","assistantMessageEvent":{"type":"text_delta","contentIndex":1,"delta":", nine, ten, e"}}
{"type":"message_update","assistantMessageEvent":{"type":"text_delta","contentIndex":1,"delta":"leven, twelve, th"}}
{"type":"message_update","assistantMessageEvent":{"type":"text_delta","contentIndex":1,"delta":"irteen, fourteen"}}
{"type":"message_update","assistantMessageEvent":{"type":"text_delta","contentIndex":1,"delta":", fifteen, six"}}
{"type":"message_end","message":{"role":"assistant","stopReason":"aborted","errorMessage":"This operation was aborted"}}
{"type":"turn_end","message":{"role":"assistant","stopReason":"aborted","errorMessage":"This operation was aborted"}}
{"type":"agent_end","willRetry":false}
{"type":"agent_settled","aborted":true}
{"type":"response","command":"abort","success":true}
"""#

    static let codex = #"""
{"id":1,"result":{}}
{"id":2,"result":{"thread":{"id":"01a275b6-171a-7603-a7b7-af17b8788a0e"},"model":"gpt-6-luna"}}
{"id":3,"result":{"turn":{"id":"01a275b6-1727-71f0-95c2-0333c55923c1","status":"inProgress"}}}
{"method":"turn/started","params":{"threadId":"01a275b6-171a-7603-a7b7-af17b8788a0e","turn":{"id":"01a275b6-1727-71f0-95c2-0333c55923c1","status":"inProgress","error":null}}}
{"method":"item/started","params":{"item":{"type":"userMessage","id":"01a275b6-1cdd-7a22-ad3e-a40f0b3e4a3f"}}}
{"method":"item/started","params":{"item":{"type":"mcpToolCall","id":"exec-88729faf-13c8-4818-bdf1-393fc91b6124","server":"wortel","tool":"check_agent","status":"inProgress","arguments":{}}}}
{"method":"item/started","params":{"item":{"type":"agentMessage","id":"msg_093b3dd9299c945c016b202ea3354487d2998cb591c82ffa0e","text":"","phase":"final_answer"}}}
{"method":"item/agentMessage/delta","params":{"turnId":"01a275b6-1727-71f0-95c2-0333c55923c1","itemId":"msg_093b3dd9","delta":"Pi"}}
{"method":"item/agentMessage/delta","params":{"turnId":"01a275b6-1727-71f0-95c2-0333c55923c1","itemId":"msg_093b3dd9","delta":" is"}}
{"method":"item/agentMessage/delta","params":{"turnId":"01a275b6-1727-71f0-95c2-0333c55923c1","itemId":"msg_093b3dd9","delta":" idle"}}
{"method":"item/agentMessage/delta","params":{"turnId":"01a275b6-1727-71f0-95c2-0333c55923c1","itemId":"msg_093b3dd9","delta":","}}
{"method":"item/agentMessage/delta","params":{"turnId":"01a275b6-1727-71f0-95c2-0333c55923c1","itemId":"msg_093b3dd9","delta":" and"}}
{"method":"item/agentMessage/delta","params":{"turnId":"01a275b6-1727-71f0-95c2-0333c55923c1","itemId":"msg_093b3dd9","delta":" its"}}
{"method":"item/agentMessage/delta","params":{"turnId":"01a275b6-1727-71f0-95c2-0333c55923c1","itemId":"msg_093b3dd9","delta":" last"}}
{"method":"item/agentMessage/delta","params":{"turnId":"01a275b6-1727-71f0-95c2-0333c55923c1","itemId":"msg_093b3dd9","delta":" answer"}}
{"method":"item/agentMessage/delta","params":{"turnId":"01a275b6-1727-71f0-95c2-0333c55923c1","itemId":"msg_093b3dd9","delta":" was"}}
{"method":"item/agentMessage/delta","params":{"turnId":"01a275b6-1727-71f0-95c2-0333c55923c1","itemId":"msg_093b3dd9","delta":":"}}
{"method":"item/agentMessage/delta","params":{"turnId":"01a275b6-1727-71f0-95c2-0333c55923c1","itemId":"msg_093b3dd9","delta":" “"}}
{"method":"item/agentMessage/delta","params":{"turnId":"01a275b6-1727-71f0-95c2-0333c55923c1","itemId":"msg_093b3dd9","delta":"all"}}
{"method":"item/agentMessage/delta","params":{"turnId":"01a275b6-1727-71f0-95c2-0333c55923c1","itemId":"msg_093b3dd9","delta":" "}}
{"method":"item/agentMessage/delta","params":{"turnId":"01a275b6-1727-71f0-95c2-0333c55923c1","itemId":"msg_093b3dd9","delta":"212"}}
{"method":"item/agentMessage/delta","params":{"turnId":"01a275b6-1727-71f0-95c2-0333c55923c1","itemId":"msg_093b3dd9","delta":" tests"}}
{"method":"item/agentMessage/delta","params":{"turnId":"01a275b6-1727-71f0-95c2-0333c55923c1","itemId":"msg_093b3dd9","delta":" pass"}}
{"method":"item/agentMessage/delta","params":{"turnId":"01a275b6-1727-71f0-95c2-0333c55923c1","itemId":"msg_093b3dd9","delta":".”"}}
{"method":"turn/completed","params":{"threadId":"01a275b6-171a-7603-a7b7-af17b8788a0e","turn":{"id":"01a275b6-1727-71f0-95c2-0333c55923c1","status":"completed","error":null}}}
{"id":4,"result":{"turn":{"id":"01a275b6-2f0d-7ff2-bb26-425d76a2b271","status":"inProgress"}}}
{"method":"turn/started","params":{"threadId":"01a275b6-171a-7603-a7b7-af17b8788a0e","turn":{"id":"01a275b6-2f0d-7ff2-bb26-425d76a2b271","status":"inProgress","error":null}}}
{"method":"item/started","params":{"item":{"type":"userMessage","id":"01a275b6-2f1a-7733-a376-3f97c1652e56"}}}
{"method":"item/started","params":{"item":{"type":"agentMessage","id":"msg_093b3dd9299c945c016b202ea57c8087d2a145573562ff5c7b","text":"","phase":"final_answer"}}}
{"method":"item/agentMessage/delta","params":{"turnId":"01a275b6-2f0d-7ff2-bb26-425d76a2b271","itemId":"msg_093b3dd9","delta":"One"}}
{"id":5,"result":{}}
{"method":"turn/completed","params":{"threadId":"01a275b6-171a-7603-a7b7-af17b8788a0e","turn":{"id":"01a275b6-2f0d-7ff2-bb26-425d76a2b271","status":"interrupted","error":null}}}
"""#

    private func objects(_ text: String) -> [[String: Any]] {
        var lines = VoiceMindLines()
        return lines.append(Data((text + "\n").utf8))
    }

    /// The events, as text: the reply's words joined, tool starts and
    /// inputs, and each turn's end.
    private func summary(_ events: [VoiceMindEvent]) -> [String] {
        var out: [String] = []
        var words = ""
        func flush() { if !words.isEmpty { out.append("text: \(words)"); words = "" } }
        for event in events {
            switch event {
            case .text(let text): words += text
            case .toolStarted(let key, let id, let name): flush(); out.append("tool \(key) \(name) \(id ?? "nil")")
            case .toolInput(let key, let input): flush(); out.append("input \(key) \(input.map { "\($0.count)" } ?? "nil")")
            case .turnDone(let error, _): flush(); out.append("done \(error ?? "ok")")
            }
        }
        flush()
        return out
    }

    func testPiTurnsFromRecordedOutput() {
        var parser = PiRPCParser()
        let events = objects(Self.pi).flatMap { parser.parse($0) }
        XCTAssertEqual(summary(events), [
            "text: Let me check the agent status now.",
            "tool 1 check_agent toolu_01Q1EQnvWERyR2H7HFVdHejF",
            "input 1 0",
            "text:  The agent Pi is idle and its last answer reported that all 212 tests pass.",
            "done ok",
            "text: One, two, three, four, five, six, seven, eight, nine, ten, eleven, twelve, thirteen, fourteen, fifteen, six",
            // Stopped on purpose: no error to tell, though Pi says "aborted".
            "done ok",
        ])
    }

    func testCodexTurnsFromRecordedOutput() {
        var parser = CodexAppServerParser()
        parser.turnRequests = [3, 4]
        var events: [VoiceMindEvent] = []
        var running: [String?] = []
        for object in objects(Self.codex) {
            let output = parser.parse(object)
            XCTAssertTrue(output.replies.isEmpty)
            events += output.events
            running.append(parser.runningTurn)
        }
        XCTAssertEqual(summary(events), [
            "tool 1 check_agent exec-88729faf-13c8-4818-bdf1-393fc91b6124",
            "input 1 0",
            "text: Pi is idle, and its last answer was: \u{201C}all 212 tests pass.\u{201D}",
            "done ok",
            "text: One",
            // Interrupted: its end, and no error.
            "done ok",
        ])
        // The turn to interrupt was known from its start's answer on.
        XCTAssertTrue(running.contains("01a275b6-2f0d-7ff2-bb26-425d76a2b271"))
        XCTAssertNil(parser.runningTurn)
    }

    /// A request of Codex's (an approval, a question) is declined at once,
    /// with its id, and is no event of the call's.
    func testCodexRequestIsDeclined() {
        var parser = CodexAppServerParser()
        let output = parser.parse(["id": 7, "method": "item/tool/requestUserInput", "params": [:] as [String: Any]])
        XCTAssertTrue(output.events.isEmpty)
        XCTAssertEqual(output.replies.count, 1)
        XCTAssertEqual(output.replies.first?["id"] as? Int, 7)
        XCTAssertNotNil(output.replies.first?["error"])
    }

    /// A failed turn says why; a refused `turn/start` ends its turn, so the
    /// call isn't left waiting.
    func testCodexFailures() {
        var parser = CodexAppServerParser()
        parser.turnRequests = [9]
        XCTAssertEqual(summary(parser.parse(["id": 9, "error": ["code": -1, "message": "Model not allowed"]]).events),
                       ["done Model not allowed"])
        let failed: [String: Any] = ["method": "turn/completed", "params": ["turn": [
            "id": "t1", "status": "failed", "error": ["message": "You've hit your usage limit."]]]]
        XCTAssertEqual(summary(parser.parse(failed).events), ["done You've hit your usage limit."])
        // A tool call of another server's (a built-in) is not Wortel's.
        let other: [String: Any] = ["method": "item/started", "params": ["item": [
            "type": "mcpToolCall", "id": "x", "server": "node_repl", "tool": "run", "arguments": [:] as [String: Any]]]]
        XCTAssertTrue(parser.parse(other).events.isEmpty)
    }

    /// The answer to a turn's start that comes after the turn's end doesn't
    /// make it the running turn again: an interrupt would go to a turn
    /// that is over, and the one running wouldn't stop.
    func testCodexLateStartAnswerIsNotRunning() {
        var parser = CodexAppServerParser()
        parser.turnRequests = [3]
        _ = parser.parse(["method": "turn/completed", "params": ["turn": ["id": "t1", "status": "completed"]]])
        _ = parser.parse(["id": 3, "result": ["turn": ["id": "t1", "status": "inProgress"]]])
        XCTAssertNil(parser.runningTurn)
    }

    func testPiErrorsAndRefusedPrompt() {
        var parser = PiRPCParser()
        let failing: [[String: Any]] = [
            ["type": "agent_start"],
            ["type": "message_end", "message": ["role": "assistant", "stopReason": "error", "errorMessage": "401 invalid x-api-key"]],
            ["type": "agent_settled", "aborted": false],
        ]
        XCTAssertEqual(summary(failing.flatMap { parser.parse($0) }), ["done 401 invalid x-api-key"])
        // The next turn starts clean.
        let fine: [[String: Any]] = [["type": "agent_start"], ["type": "agent_settled", "aborted": false]]
        XCTAssertEqual(summary(fine.flatMap { parser.parse($0) }), ["done ok"])
        let refused: [String: Any] = ["type": "response", "command": "prompt", "success": false,
                                      "error": "Agent is already processing."]
        XCTAssertEqual(summary(parser.parse(refused)), ["done Agent is already processing."])
        // Another command's refusal is no turn's end.
        XCTAssertTrue(parser.parse(["type": "response", "command": "abort", "success": false]).isEmpty)
    }

    // MARK: Claude Code

    /// The shapes `claude -p` streams, as the call has always read them: a
    /// tool block's input pieces joined when it stops, the result's error
    /// and cache counts.
    func testClaudeStream() {
        let lines: [[String: Any]] = [
            ["type": "stream_event", "event": ["type": "message_start"]],
            ["type": "stream_event", "event": ["type": "content_block_start", "index": 0, "content_block": ["type": "text", "text": ""]]],
            ["type": "stream_event", "event": ["type": "content_block_delta", "index": 0, "delta": ["type": "text_delta", "text": "Sending it."]]],
            ["type": "stream_event", "event": ["type": "content_block_stop", "index": 0]],
            ["type": "stream_event", "event": ["type": "content_block_start", "index": 1, "content_block": [
                "type": "tool_use", "id": "toolu_01", "name": "mcp__wortel__ask_agent", "input": [:] as [String: Any]]]],
            ["type": "stream_event", "event": ["type": "content_block_delta", "index": 1, "delta": ["type": "input_json_delta", "partial_json": "{\"message\": \"Fr"]]],
            ["type": "stream_event", "event": ["type": "content_block_delta", "index": 1, "delta": ["type": "input_json_delta", "partial_json": "om the voice call: run the tests\"}"]]],
            ["type": "stream_event", "event": ["type": "content_block_stop", "index": 1]],
            ["type": "stream_event", "event": ["type": "content_block_start", "index": 2, "content_block": [
                "type": "tool_use", "id": "toolu_02", "name": "mcp__wortel__check_agent", "input": [:] as [String: Any]]]],
            ["type": "stream_event", "event": ["type": "content_block_stop", "index": 2]],
            ["type": "result", "subtype": "success", "is_error": false,
             "usage": ["cache_creation_input_tokens": 120, "cache_read_input_tokens": 3400]],
            ["type": "result", "subtype": "error_during_execution", "is_error": true, "result": ""],
        ]
        var parser = ClaudeStreamParser()
        var events: [VoiceMindEvent] = []
        for line in lines { events += parser.parse(line) }
        XCTAssertEqual(summary(events), [
            "text: Sending it.",
            "tool 1 ask_agent toolu_01",
            "input 1 1",
            "tool 2 check_agent toolu_02",
            // No pieces is no input: `{}`.
            "input 2 0",
            "done ok",
            "done The reply stopped (error_during_execution).",
        ])
        if case .toolInput(_, let input) = events[2] {
            XCTAssertEqual(input?["message"] as? String, "From the voice call: run the tests")
        } else {
            XCTFail("the ask's input")
        }
        if case .turnDone(_, let cache) = events[5] {
            XCTAssertEqual(cache?.written, 120)
            XCTAssertEqual(cache?.read, 3400)
        }
    }

    // MARK: The pieces

    /// A JSON string may hold U+2028; only LF ends a line, and a line comes
    /// whole however the pipe cuts it.
    func testLinesSplitOnLineFeedOnly() {
        var lines = VoiceMindLines()
        XCTAssertTrue(lines.append(Data("{\"a\":\"x\u{2028}".utf8)).isEmpty)
        let objects = lines.append(Data("y\"}\n{\"b\":1}\n{\"c\"".utf8))
        XCTAssertEqual(objects.count, 2)
        XCTAssertEqual(objects.first?["a"] as? String, "x\u{2028}y")
    }

    /// A line past the limit is dropped up to its end, not held for the
    /// rest of the call; the lines after it are read (review of 1d8df1b2).
    func testLinesDropALineTooLong() {
        var lines = VoiceMindLines(limit: 16)
        XCTAssertTrue(lines.append(Data("{\"a\":\"0123456789".utf8)).isEmpty)
        XCTAssertTrue(lines.append(Data("0123456789".utf8)).isEmpty)
        let objects = lines.append(Data("still\"}\n{\"b\":1}\n".utf8))
        XCTAssertEqual(objects.count, 1)
        XCTAssertEqual(objects.first?["b"] as? Int, 1)
        // A long line that comes whole in one read is dropped too.
        XCTAssertEqual(lines.append(Data("{\"c\":\"0123456789012345\"}\n{\"d\":2}\n".utf8)).map { $0.keys.first }, ["d"])
    }

    func testJoinerSpacesBlocksOnce() {
        var joiner = VoiceMindJoiner()
        joiner.turnStarts()
        joiner.blockStarts()
        XCTAssertEqual(joiner.join("Let me check."), "Let me check.")
        joiner.blockStarts()
        XCTAssertEqual(joiner.join("It is idle."), " It is idle.")
        joiner.blockStarts()
        XCTAssertEqual(joiner.join(" Already spaced."), " Already spaced.")
        // A new turn starts with no space.
        joiner.turnStarts()
        joiner.blockStarts()
        XCTAssertEqual(joiner.join("Hello."), "Hello.")
    }

    /// Turns of an engine that takes one at a time run in order, a stop
    /// goes only to a running one, and each end starts the next.
    func testQueue() {
        var queue = VoiceMindQueue()
        XCTAssertFalse(queue.interrupt())
        XCTAssertEqual(queue.send("one"), "one")
        XCTAssertNil(queue.send("two"))
        XCTAssertNil(queue.send("three"))
        XCTAssertTrue(queue.interrupt())
        XCTAssertTrue(queue.stopWanted)
        XCTAssertEqual(queue.finished(), "two")
        XCTAssertFalse(queue.stopWanted)
        XCTAssertEqual(queue.finished(), "three")
        XCTAssertNil(queue.finished())
        XCTAssertFalse(queue.running)
        XCTAssertEqual(queue.send("four"), "four")
    }

    func testToolNames() {
        XCTAssertEqual(voiceToolName("mcp__wortel__ask_agent"), "ask_agent")
        XCTAssertEqual(voiceToolName("ask_agent"), "ask_agent")
        XCTAssertEqual(voiceToolName("mcp__other__ask_agent"), "mcp__other__ask_agent")
    }
}
