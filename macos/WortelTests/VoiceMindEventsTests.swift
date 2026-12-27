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

    /// `opencode serve`'s event stream, recorded from OpenCode 2.4.3 on
    /// 2026-12-14 (only `location` and long results taken out): a turn that
    /// called `check_agent`, then a failure recorded the same day.
    static let openCodeTurn = #"""
    data: {"type":"session.execution.started","data":{"sessionID":"ses_d89eab7dfffedh62LQK3jNhjJW"}}
    data: {"type":"session.inbox.delivered","data":{"sessionID":"ses_d89eab7dfffedh62LQK3jNhjJW","inboxID":"msg_27615536d001YTB23lPQFI9naS"}}
    data: {"type":"session.reasoning.started","data":{"sessionID":"ses_d89eab7dfffedh62LQK3jNhjJW","assistantMessageID":"msg_276155378001f9iEztFE1CR0gK","ordinal":0,"native":{"reasoningField":"reasoning_content"}}}
    data: {"type":"session.text.started","data":{"sessionID":"ses_d89eab7dfffedh62LQK3jNhjJW","assistantMessageID":"msg_276155378001f9iEztFE1CR0gK","ordinal":0}}
    data: {"type":"session.text.delta","data":{"sessionID":"ses_d89eab7dfffedh62LQK3jNhjJW","assistantMessageID":"msg_276155378001f9iEztFE1CR0gK","ordinal":0,"delta":"Let me check the agent now.\n"}}
    data: {"type":"session.tool.input.started","data":{"sessionID":"ses_d89eab7dfffedh62LQK3jNhjJW","assistantMessageID":"msg_276155378001f9iEztFE1CR0gK","id":"5627ad3f-ca16-455a-ab4a-0ceb94a98937","name":"wortel_check_agent"}}
    data: {"type":"session.tool.called","data":{"sessionID":"ses_d89eab7dfffedh62LQK3jNhjJW","assistantMessageID":"msg_276155378001f9iEztFE1CR0gK","id":"5627ad3f-ca16-455a-ab4a-0ceb94a98937","input":{},"executed":false}}
    data: {"type":"session.text.ended","data":{"sessionID":"ses_d89eab7dfffedh62LQK3jNhjJW","assistantMessageID":"msg_276155378001f9iEztFE1CR0gK","ordinal":0,"text":"Let me check the agent now.\n"}}
    data: {"type":"session.tool.success","data":{"sessionID":"ses_d89eab7dfffedh62LQK3jNhjJW","assistantMessageID":"msg_276155378001f9iEztFE1CR0gK","id":"5627ad3f-ca16-455a-ab4a-0ceb94a98937","content":[{"type":"text","text":"Pi is idle. Its last answer: all 212 tests pass."}],"executed":false}}
    data: {"type":"session.reasoning.started","data":{"sessionID":"ses_d89eab7dfffedh62LQK3jNhjJW","assistantMessageID":"msg_2761565eb001G3en5YCq33rf1A","ordinal":0,"native":{"reasoningField":"reasoning_content"}}}
    data: {"type":"session.text.started","data":{"sessionID":"ses_d89eab7dfffedh62LQK3jNhjJW","assistantMessageID":"msg_2761565eb001G3en5YCq33rf1A","ordinal":0}}
    data: {"type":"session.text.delta","data":{"sessionID":"ses_d89eab7dfffedh62LQK3jNhjJW","assistantMessageID":"msg_2761565eb001G3en5YCq33rf1A","ordinal":0,"delta":"The agent is idle and says all 212 tests passed."}}
    data: {"type":"session.text.ended","data":{"sessionID":"ses_d89eab7dfffedh62LQK3jNhjJW","assistantMessageID":"msg_2761565eb001G3en5YCq33rf1A","ordinal":0,"text":"The agent is idle and says all 212 tests passed."}}
    data: {"type":"session.execution.succeeded","data":{"sessionID":"ses_d89eab7dfffedh62LQK3jNhjJW"}}
    data: {"type":"session.text.delta","data":{"sessionID":"ses_d89e9fb34ffeYLvOsqG9E11zEm","assistantMessageID":"msg_x","ordinal":0,"delta":"Another conversation's words."}}
    data: {"type":"session.execution.started","data":{"sessionID":"ses_d89eab7dfffedh62LQK3jNhjJW"}}
    data: {"type":"session.execution.failed","data":{"sessionID":"ses_d89eab7dfffedh62LQK3jNhjJW","error":{"type":"provider.free-limit","message":"Free usage limit reached. Connect a provider or subscribe to OpenCode Go to keep going, or switch models.","status":429}}}
    """#

    /// Gemini CLI 0.73.0's `--acp`, 2026-12-14: a turn with a tool call (the
    /// words before it, its `tool_call` with a title and no input, its
    /// result, the words after), a stopped one, and a refused one. Thoughts,
    /// usage and the command list cut to what is read.
    static let gemini = #"""
{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"006a3ffd","update":{"sessionUpdate":"available_commands_update","availableCommands":[{"name":"memory","description":"Manage memory."}]}}}
{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"006a3ffd","update":{"sessionUpdate":"agent_thought_chunk","content":{"type":"text","text":"**Executing external tool call**\nI am preparing"}}}}
{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"006a3ffd","update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"I will check the agent for you right now."}}}}
{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"006a3ffd","update":{"sessionUpdate":"usage_update","used":307,"size":1048576}}}
{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"006a3ffd","update":{"sessionUpdate":"tool_call","toolCallId":"mcp_wortel_check_agent__call_5425803771631777912","status":"in_progress","title":"check_agent (wortel MCP Server)","content":[],"locations":[],"kind":"other"}}}
{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"006a3ffd","update":{"sessionUpdate":"tool_call_update","toolCallId":"mcp_wortel_check_agent__call_5425803771631777912","status":"completed","content":[{"type":"content","content":{"type":"text","text":"Pi is idle."}}]}}}
{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"006a3ffd","update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"It says that Pi is idle and all 212"}}}}
{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"006a3ffd","update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":" tests pass."}}}}
{"jsonrpc":"2.0","id":3,"result":{"stopReason":"end_turn","usage":{"inputTokens":895,"outputTokens":49,"thoughtTokens":354,"totalTokens":944}}}
{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"006a3ffd","update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"One, two, three, four, five,"}}}}
{"jsonrpc":"2.0","id":4,"result":{"stopReason":"cancelled"}}
{"jsonrpc":"2.0","id":5,"error":{"code":500,"message":"This model models/gemini-2.5-pro is no longer available to new users."}}
"""#

    /// A reply, then two turns stopped before a word.
    static let openCodeStopped = #"""
    data: {"type":"session.text.delta","data":{"sessionID":"ses_d89e9fb34ffeYLvOsqG9E11zEm","assistantMessageID":"msg_2761604ee001BcnjwXxU8taoy7","ordinal":0,"delta":"Rivers carve paths through the earth, nourish life along their banks, and carry stories to the sea."}}
    data: {"type":"session.text.ended","data":{"sessionID":"ses_d89e9fb34ffeYLvOsqG9E11zEm","assistantMessageID":"msg_2761604ee001BcnjwXxU8taoy7","ordinal":0,"text":"Rivers carve paths through the earth, nourish life along their banks, and carry stories to the sea."}}
    data: {"type":"session.execution.succeeded","data":{"sessionID":"ses_d89e9fb34ffeYLvOsqG9E11zEm"}}
    data: {"type":"session.execution.started","data":{"sessionID":"ses_d89e9fb34ffeYLvOsqG9E11zEm"}}
    data: {"type":"session.inbox.delivered","data":{"sessionID":"ses_d89e9fb34ffeYLvOsqG9E11zEm","inboxID":"msg_2761618d20017wg2y64410jLIz"}}
    data: {"type":"session.step.failed","data":{"sessionID":"ses_d89e9fb34ffeYLvOsqG9E11zEm","assistantMessageID":"msg_2761618df001fYSFUkH5Yi2PAD","error":{"type":"aborted","message":"Step interrupted"}}}
    data: {"type":"session.execution.interrupted","data":{"sessionID":"ses_d89e9fb34ffeYLvOsqG9E11zEm","reason":"user"}}
    data: {"type":"session.execution.started","data":{"sessionID":"ses_d89e9fb34ffeYLvOsqG9E11zEm"}}
    data: {"type":"session.inbox.delivered","data":{"sessionID":"ses_d89e9fb34ffeYLvOsqG9E11zEm","inboxID":"msg_276161a61001NpqJH31BAgBCv8"}}
    data: {"type":"session.step.failed","data":{"sessionID":"ses_d89e9fb34ffeYLvOsqG9E11zEm","assistantMessageID":"msg_276161a6e0016EoxN4nnnvJ5IW","error":{"type":"aborted","message":"Step interrupted"}}}
    data: {"type":"session.execution.interrupted","data":{"sessionID":"ses_d89e9fb34ffeYLvOsqG9E11zEm","reason":"user"}}
    """#

    /// OpenCode's own `read`, allowed in the call's folder only.
    static let openCodeOwnTool = #"""
    data: {"type":"session.text.started","data":{"sessionID":"ses_d89e81fd7ffes9cHBtbiHw1mtv","assistantMessageID":"msg_27617e0450017ltwCog72tBKLa","ordinal":0}}
    data: {"type":"session.text.delta","data":{"sessionID":"ses_d89e81fd7ffes9cHBtbiHw1mtv","assistantMessageID":"msg_27617e0450017ltwCog72tBKLa","ordinal":0,"delta":"Let me read that file for you now.\n"}}
    data: {"type":"session.tool.input.started","data":{"sessionID":"ses_d89e81fd7ffes9cHBtbiHw1mtv","assistantMessageID":"msg_27617e0450017ltwCog72tBKLa","id":"566ef5e1-b531-4392-a1ef-fc18ad34eb75","name":"read"}}
    data: {"type":"session.tool.input.started","data":{"sessionID":"ses_d89e81fd7ffes9cHBtbiHw1mtv","assistantMessageID":"msg_27617e0450017ltwCog72tBKLa","id":"1c72d991-5082-4d42-bea0-5737947cceb2","name":"read"}}
    data: {"type":"session.tool.called","data":{"sessionID":"ses_d89e81fd7ffes9cHBtbiHw1mtv","assistantMessageID":"msg_27617e0450017ltwCog72tBKLa","id":"566ef5e1-b531-4392-a1ef-fc18ad34eb75","input":{"path":"/etc/hosts"},"executed":false}}
    data: {"type":"session.tool.called","data":{"sessionID":"ses_d89e81fd7ffes9cHBtbiHw1mtv","assistantMessageID":"msg_27617e0450017ltwCog72tBKLa","id":"1c72d991-5082-4d42-bea0-5737947cceb2","input":{"limit":1},"executed":false}}
    data: {"type":"session.text.ended","data":{"sessionID":"ses_d89e81fd7ffes9cHBtbiHw1mtv","assistantMessageID":"msg_27617e0450017ltwCog72tBKLa","ordinal":0,"text":"Let me read that file for you now.\n"}}
    data: {"type":"session.tool.failed","data":{"sessionID":"ses_d89e81fd7ffes9cHBtbiHw1mtv","assistantMessageID":"msg_27617e0450017ltwCog72tBKLa","id":"1c72d991-5082-4d42-bea0-5737947cceb2","error":{"type":"tool.execution","message":"Invalid arguments for tool \"read\":\n- path: Missing key\n\nArguments provided:\n{\n  \"limit\": 1\n}\n\nUpdate the arguments and call the tool again."},"executed":false}}
    data: {"type":"session.tool.failed","data":{"sessionID":"ses_d89e81fd7ffes9cHBtbiHw1mtv","assistantMessageID":"msg_27617e0450017ltwCog72tBKLa","id":"566ef5e1-b531-4392-a1ef-fc18ad34eb75","error":{"type":"permission.rejected","message":"Permission denied: external_directory"},"executed":false}}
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
            case .used(let tokens, let cost): flush(); out.append("used \(tokens) \(cost.map { "\($0)" } ?? "nil")")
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
             "total_cost_usd": 0.25,
             "usage": ["input_tokens": 2, "output_tokens": 14, "cache_creation_input_tokens": 120, "cache_read_input_tokens": 3400]],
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
            // Not the 3400 read again from the cache.
            "used 136 0.25",
            "done ok",
            "done The reply stopped. Say it again.",
        ])
        if case .toolInput(_, let input) = events[2] {
            XCTAssertEqual(input?["message"] as? String, "From the voice call: run the tests")
        } else {
            XCTFail("the ask's input")
        }
        if case .turnDone(_, let cache) = events[6] {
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

    // MARK: Gemini CLI

    /// The words as they come, Wortel's tool by its own name with no id and
    /// no input (Gemini CLI's stream has neither), a space between the
    /// block before the tool and the one after, and each prompt's response
    /// as the turn's end: done, stopped, or failed with its reason. Another
    /// conversation's updates, thoughts and usage are nothing.
    func testGeminiTurnsFromRecordedOutput() {
        var parser = GeminiACPParser()
        parser.session = "006a3ffd"
        var events: [VoiceMindEvent] = []
        let all = objects(Self.gemini)
        // The three turns' updates and ends: prompt ids 3, 4 and 5, each sent
        // before its updates come, as the call does.
        let ends = all.indices.filter { all[$0]["id"] != nil }
        var start = 0
        for (index, id) in zip(ends, [3, 4, 5]) {
            parser.promptSent(id: id)
            for object in all[start...index] { events += parser.parse(object) }
            start = index + 1
        }
    }

    /// A response that isn't the prompt's (`session/new`'s), a session that
    /// isn't the call's, and a tool of Gemini CLI's own are nothing, and a
    /// turn that stopped for another reason says so.
    func testGeminiLeavesOutWhatIsNotTheTurns() {
        var parser = GeminiACPParser()
        parser.session = "a"
        parser.promptSent(id: 7)
        func line(_ json: String) -> [VoiceMindEvent] {
            parser.parse(try! JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Any])
        }
        XCTAssertTrue(line(#"{"jsonrpc":"2.0","id":2,"result":{"sessionId":"a"}}"#).isEmpty)
        XCTAssertTrue(line(#"{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"b","update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"Hi"}}}}"#).isEmpty)
        XCTAssertTrue(line(#"{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"a","update":{"sessionUpdate":"tool_call","toolCallId":"read_file__call_1","title":"ReadFile"}}}"#).isEmpty)
        // A tool call reported twice is one block.
        let call = #"{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"a","update":{"sessionUpdate":"tool_call","toolCallId":"mcp_wortel_ask_agent__call_9","title":"ask_agent"}}}"#
        XCTAssertEqual(summary(line(call)), ["tool 1 ask_agent nil"])
        XCTAssertTrue(line(call).isEmpty)
        XCTAssertEqual(summary(line(#"{"jsonrpc":"2.0","id":7,"result":{"stopReason":"max_tokens"}}"#)), ["done The reply was cut off. Ask again for a shorter answer."])
        // Its end is counted once.
        XCTAssertTrue(line(#"{"jsonrpc":"2.0","id":7,"result":{"stopReason":"end_turn"}}"#).isEmpty)
    }

    func testGeminiToolNames() {
        XCTAssertEqual(VoiceMindLaunch.geminiTool(callID: "mcp_wortel_check_agent__call_5425803771631777912"), "check_agent")
        XCTAssertEqual(VoiceMindLaunch.geminiTool(callID: "mcp_wortel_search_this_call__call_1"), "search_this_call")
        XCTAssertNil(VoiceMindLaunch.geminiTool(callID: "read_file__call_1"))
        XCTAssertNil(VoiceMindLaunch.geminiTool(callID: "mcp_other_check_agent__call_1"))
        XCTAssertNil(VoiceMindLaunch.geminiTool(callID: "mcp_wortel___call_1"))
        XCTAssertFalse(VoiceMindEngine.gemini.knowsToolInput)
        XCTAssertTrue(VoiceMindEngine.opencode.knowsToolInput)
    }

    // MARK: OpenCode

    private static let openCodeSession = "ses_d89eab7dfffedh62LQK3jNhjJW"

    private func openCodeEvents(_ text: String, session: String, parser: inout OpenCodeEventParser) -> [VoiceMindEvent] {
        parser.session = session
        return text.split(separator: "\n").compactMap { OpenCodeEventParser.event(inLine: String($0.drop { $0 == " " })) }
            .flatMap { parser.parse($0) }
    }

    /// The words as they come, Wortel's tool by its own name with
    /// OpenCode's id for it, its input, the turn's end, and a failure's
    /// reason; another conversation's events are nothing.
    func testOpenCodeTurnsFromRecordedOutput() {
        var parser = OpenCodeEventParser()
        let events = openCodeEvents(Self.openCodeTurn, session: Self.openCodeSession, parser: &parser)
        XCTAssertEqual(summary(events), [
            "text: Let me check the agent now.\n",
            "tool 1 check_agent 5627ad3f-ca16-455a-ab4a-0ceb94a98937",
            "input 1 0",
            // The first block ended in a line break: no space added.
            "text: The agent is idle and says all 212 tests passed.",
            "done ok",
            "done Free usage limit reached. Connect a provider or subscribe to OpenCode Go to keep going, or switch models.",
        ])
        XCTAssertFalse(parser.running)
        XCTAssertEqual(parser.executions, 2)
    }

    /// A turn stopped (`/interrupt`) ends with no error; a stop is only
    /// for a running execution.
    func testOpenCodeStoppedTurns() {
        var parser = OpenCodeEventParser()
        var running: [Bool] = []
        parser.session = "ses_d89e9fb34ffeYLvOsqG9E11zEm"
        for line in Self.openCodeStopped.split(separator: "\n") {
            guard let event = OpenCodeEventParser.event(inLine: String(line.drop { $0 == " " })) else { continue }
            _ = parser.parse(event)
            running.append(parser.running)
        }
        XCTAssertEqual(running, [false, false, false, true, true, true, false, true, true, true, false])
        let events = openCodeEvents(Self.openCodeStopped, session: "ses_d89e9fb34ffeYLvOsqG9E11zEm", parser: &parser)
        XCTAssertEqual(summary(events).filter { $0.hasPrefix("done") }, ["done ok", "done ok", "done ok"])
    }

    /// OpenCode's own `read` is no tool of the call's: its words come,
    /// its calls don't.
    func testOpenCodeOwnToolIsLeftOut() {
        var parser = OpenCodeEventParser()
        let events = openCodeEvents(Self.openCodeOwnTool, session: "ses_d89e81fd7ffes9cHBtbiHw1mtv", parser: &parser)
        XCTAssertEqual(summary(events), ["text: Let me read that file for you now.\n"])
    }

    /// Nothing counts before the call's conversation is known, and only a
    /// `data:` line is an event.
    func testOpenCodeEventLines() {
        var parser = OpenCodeEventParser()
        let line = #"data: {"type":"session.text.delta","data":{"sessionID":"ses_a","delta":"Hi"}}"#
        guard let event = OpenCodeEventParser.event(inLine: line) else { return XCTFail("no event") }
        XCTAssertTrue(parser.parse(event).isEmpty)
        XCTAssertNil(OpenCodeEventParser.event(inLine: ": heartbeat"))
        XCTAssertNil(OpenCodeEventParser.event(inLine: "event: message"))
        XCTAssertNil(OpenCodeEventParser.event(inLine: "data: not json"))
    }
}
