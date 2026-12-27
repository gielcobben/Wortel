import Foundation

/// What a mind's output comes to, the same for every engine
/// (`VoiceMindEngine`), so the call (`VoiceBrain`) doesn't know which runs.
/// Foundation only, so `VoiceMindEventsTests` can read recorded output of
/// each through its parser.
///
/// Every message sent to a mind ends in exactly one `turnDone`, in the
/// order they were sent, interrupted or not: `VoiceBrain` counts turns by it.
enum VoiceMindEvent {
    /// Words of the reply, as they are written.
    case text(String)
    /// A tool call starts: `key` is the parser's own for this block, `id`
    /// the engine's (the one its tool call over the tool server carries,
    /// when it carries one: `VoiceToolServer.toolUseId`), `name` the tool's
    /// as Wortel serves it ("ask_agent", never "mcp__wortel__ask_agent").
    case toolStarted(key: Int, id: String?, name: String)
    /// The same block's input, complete; nil when it couldn't be read.
    case toolInput(key: Int, input: [String: Any]?)
    /// The turn is over: an error to say, or nil (done, or interrupted).
    /// `cache`: prompt-cache tokens written and read, when the engine says.
    case turnDone(error: String?, cache: (written: Int, read: Int)?)
    /// What the turn about to be done used, just before its `turnDone`,
    /// when the engine says: its new tokens (read, written to the cache and
    /// answered; not those read again from the cache, the whole
    /// conversation each turn), and what the process says it has cost so
    /// far, in dollars at API prices. Claude Code only, for now.
    case used(tokens: Int, costSoFar: Double?)
}

/// A tool's name as Wortel serves it: Claude Code and Pi prefix it with
/// the server's (`mcp__wortel__`).
func voiceToolName(_ name: String) -> String {
    let prefix = "mcp__\(VoiceMindLaunch.serverName)__"
    return name.hasPrefix(prefix) ? String(name.dropFirst(prefix.count)) : name
}

/// Lines of JSON from a pipe, split on LF only: JSON strings may hold
/// U+2028, which a line reader that splits there would cut (Pi's RPC
/// documentation warns of it).
///
/// A line is held at most `limit` bytes: past it (an engine gone wrong, a
/// line that never ends) it is dropped, up to its end, rather than held
/// in memory for the rest of the call (review of 1d8df1b2).
struct VoiceMindLines {
    private var pending = Data()
    /// The line being read grew past `limit`: what is left of it, up to
    /// its newline, is dropped as it comes.
    private var dropping = false
    let limit: Int

    init(limit: Int = 4 << 20) { self.limit = limit }

    mutating func append(_ data: Data) -> [[String: Any]] {
        var data = data[...]
        if dropping {
            guard let newline = data.firstIndex(of: UInt8(ascii: "\n")) else { return [] }
            data = data[data.index(after: newline)...]
            dropping = false
        }
        pending.append(contentsOf: data)
        var objects: [[String: Any]] = []
        while let newline = pending.firstIndex(of: UInt8(ascii: "\n")) {
            let line = pending[pending.startIndex..<newline]
            pending.removeSubrange(pending.startIndex...newline)
            guard line.count <= limit else { continue }
            if let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any] {
                objects.append(object)
            }
        }
        if pending.count > limit {
            pending = Data()
            dropping = true
        }
        return objects
    }
}

/// Words of a new block join the last block's with a space: Pi and Codex
/// stream each block (a sentence before a tool call, the answer after it)
/// on its own, with nothing between them ("Let me check.It is idle").
struct VoiceMindJoiner {
    private var wrote = false
    private var endsInSpace = true
    private var newBlock = false

    mutating func blockStarts() { newBlock = true }

    mutating func turnStarts() {
        wrote = false
        endsInSpace = true
        newBlock = false
    }

    mutating func join(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        var text = text
        if newBlock, wrote, !endsInSpace, !(text.first?.isWhitespace ?? true) { text = " " + text }
        newBlock = false
        wrote = true
        endsInSpace = text.last?.isWhitespace ?? false
        return text
    }
}

// MARK: Claude Code

/// `claude -p --output-format stream-json --include-partial-messages`:
/// `stream_event`s with the API's content blocks, and a `result` per
/// message sent.
struct ClaudeStreamParser {
    private var nextKey = 0
    /// The tool blocks of the message being streamed, by their index in it.
    private var open: [Int: (key: Int, json: String)] = [:]

    mutating func parse(_ event: [String: Any]) -> [VoiceMindEvent] {
        switch event["type"] as? String {
        case "stream_event":
            guard let inner = event["event"] as? [String: Any] else { return [] }
            let index = inner["index"] as? Int
            switch inner["type"] as? String {
            case "content_block_start":
                if let index { open[index] = nil }
                guard let index, let block = inner["content_block"] as? [String: Any],
                      block["type"] as? String == "tool_use", let name = block["name"] as? String else { return [] }
                nextKey += 1
                open[index] = (nextKey, "")
                return [.toolStarted(key: nextKey, id: (block["id"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                                     name: voiceToolName(name))]
            case "content_block_delta":
                guard let delta = inner["delta"] as? [String: Any] else { return [] }
                switch delta["type"] as? String {
                case "text_delta":
                    return (delta["text"] as? String).map { [.text($0)] } ?? []
                case "input_json_delta":
                    if let index, let piece = delta["partial_json"] as? String { open[index]?.json += piece }
                    return []
                default:
                    return []
                }
            case "content_block_stop":
                guard let index, let block = open.removeValue(forKey: index) else { return [] }
                // No pieces is no input: `{}`.
                let json = block.json.isEmpty ? "{}" : block.json
                let input = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]
                return [.toolInput(key: block.key, input: input)]
            default:
                return []
            }
        case "result":
            open = [:]
            let usage = event["usage"] as? [String: Any]
            let cache = usage.map { ($0["cache_creation_input_tokens"] as? Int ?? -1, $0["cache_read_input_tokens"] as? Int ?? -1) }
            // Its `usage` is the turn's own and its `total_cost_usd` the
            // process's so far (2.1.358, two turns in one process,
            // 2026-12-27).
            let tokens = usage.map { usage in
                ["input_tokens", "cache_creation_input_tokens", "output_tokens"].reduce(0) { $0 + (usage[$1] as? Int ?? 0) }
            } ?? 0
            let used: [VoiceMindEvent] = tokens > 0 ? [.used(tokens: tokens, costSoFar: event["total_cost_usd"] as? Double)] : []
            guard event["is_error"] as? Bool == true else { return used + [.turnDone(error: nil, cache: cache)] }
            let message = (event["result"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? "The reply stopped. Say it again."
            return used + [.turnDone(error: message, cache: cache)]
        default:
            return []
        }
    }
}

// MARK: Pi

/// `pi --mode rpc`: `message_update`s whose `assistantMessageEvent` is a
/// text or tool-call piece, and `agent_settled` once Pi will do nothing
/// more for the prompt. Read from Pi 1.10.0's documentation and its output
/// (2026-12-14).
struct PiRPCParser {
    private var nextKey = 0
    /// Tool-call blocks by their index in the message being streamed.
    private var open: [Int: Int] = [:]
    private var joiner = VoiceMindJoiner()
    /// The turn's error, said once it settles.
    private var error: String?

    mutating func parse(_ event: [String: Any]) -> [VoiceMindEvent] {
        switch event["type"] as? String {
        case "agent_start":
            joiner.turnStarts()
            error = nil
            return []
        case "message_start":
            open = [:]
            return []
        case "message_update":
            guard let update = event["assistantMessageEvent"] as? [String: Any] else { return [] }
            let index = update["contentIndex"] as? Int ?? -1
            switch update["type"] as? String {
            case "text_start":
                joiner.blockStarts()
                return []
            case "text_delta":
                guard let delta = update["delta"] as? String else { return [] }
                let text = joiner.join(delta)
                return text.isEmpty ? [] : [.text(text)]
            case "toolcall_start":
                guard let name = update["toolName"] as? String else { return [] }
                nextKey += 1
                open[index] = nextKey
                joiner.blockStarts()
                return [.toolStarted(key: nextKey, id: update["id"] as? String, name: voiceToolName(name))]
            case "toolcall_end":
                let call = update["toolCall"] as? [String: Any]
                var events: [VoiceMindEvent] = []
                let key: Int
                if let known = open.removeValue(forKey: index) {
                    key = known
                } else {
                    // An end without its start: both, so the call is known.
                    nextKey += 1
                    key = nextKey
                    events.append(.toolStarted(key: key, id: call?["id"] as? String,
                                               name: voiceToolName(call?["name"] as? String ?? "")))
                }
                events.append(.toolInput(key: key, input: call?["arguments"] as? [String: Any]))
                return events
            default:
                return []
            }
        case "message_end":
            // An aborted message says "This operation was aborted": not an
            // error to tell, it was stopped on purpose.
            if let message = event["message"] as? [String: Any], message["role"] as? String == "assistant",
               message["stopReason"] as? String == "error" {
                error = (message["errorMessage"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "The reply stopped. Say it again."
            }
            return []
        case "auto_retry_end":
            if event["success"] as? Bool == false {
                error = (event["finalError"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? error
            }
            return []
        case "agent_settled":
            let aborted = event["aborted"] as? Bool == true
            defer { error = nil; open = [:] }
            return [.turnDone(error: aborted ? nil : error, cache: nil)]
        case "response":
            // A prompt Pi refused never runs, and settles nothing.
            guard event["command"] as? String == "prompt", event["success"] as? Bool == false else { return [] }
            let message = (event["error"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Pi didn\u{2019}t take the message."
            return [.turnDone(error: message, cache: nil)]
        default:
            return []
        }
    }
}

// MARK: Codex

/// `codex app-server`: JSON-RPC 2.0 over stdio. Notifications carry the
/// reply (`item/agentMessage/delta`), Wortel's tool calls (`item/started`
/// of an `mcpToolCall`) and the turn's end (`turn/completed`); responses
/// answer `turn/start` with the turn's id; and the server may ask the
/// client something, which is answered no. Read from the schema
/// `codex app-server generate-json-schema` wrote, Codex 0.174.0
/// (2026-12-14).
struct CodexAppServerParser {
    private var nextKey = 0
    private var joiner = VoiceMindJoiner()
    private var error: String?
    /// Ids of `turn/start` requests not yet answered.
    var turnRequests: Set<Int> = []
    /// The turn running now, once known: what `turn/interrupt` names.
    private(set) var runningTurn: String?
    private var finishedTurns: [String] = []

    struct Output {
        var events: [VoiceMindEvent] = []
        /// Answers to write back: a request of the server's, refused.
        var replies: [[String: Any]] = []
        /// The id of a response to a request of the client's, other than a
        /// turn's start, and its result or error.
        var response: (id: Int, result: [String: Any]?, error: String?)?
    }

    mutating func parse(_ message: [String: Any]) -> Output {
        var output = Output()
        let method = message["method"] as? String
        if let id = message["id"], let method {
            // A request of the server's (an approval, a question for the
            // user): nothing here asks the user, so it is declined.
            output.replies.append(["id": id, "error": ["code": -32601, "message": "Not supported by Wortel\u{2019}s voice call: \(method)"]])
            return output
        }
        if let id = message["id"] as? Int {
            let failure = ((message["error"] as? [String: Any])?["message"] as? String)
                ?? (message["error"] != nil ? "The request failed." : nil)
            if turnRequests.remove(id) != nil {
                if let failure {
                    output.events.append(.turnDone(error: failure, cache: nil))
                } else if let turn = (message["result"] as? [String: Any])?["turn"] as? [String: Any],
                          let turnId = turn["id"] as? String, !finishedTurns.contains(turnId) {
                    runningTurn = turnId
                }
            } else {
                output.response = (id, message["result"] as? [String: Any], failure)
            }
            return output
        }
        let params = message["params"] as? [String: Any] ?? [:]
        switch method {
        case "turn/started":
            if let turn = params["turn"] as? [String: Any], let id = turn["id"] as? String { runningTurn = id }
            joiner.turnStarts()
            error = nil
        case "item/started":
            guard let item = params["item"] as? [String: Any] else { break }
            switch item["type"] as? String {
            case "agentMessage":
                joiner.blockStarts()
            case "mcpToolCall":
                guard item["server"] as? String == VoiceMindLaunch.serverName, let tool = item["tool"] as? String else { break }
                nextKey += 1
                joiner.blockStarts()
                output.events.append(.toolStarted(key: nextKey, id: item["id"] as? String, name: tool))
                output.events.append(.toolInput(key: nextKey, input: item["arguments"] as? [String: Any] ?? [:]))
            default:
                break
            }
        case "item/agentMessage/delta":
            if let delta = params["delta"] as? String {
                let text = joiner.join(delta)
                if !text.isEmpty { output.events.append(.text(text)) }
            }
        case "error":
            // One it will retry is not the turn's end.
            if params["willRetry"] as? Bool != true {
                error = ((params["error"] as? [String: Any])?["message"] as? String) ?? error
            }
        case "turn/completed":
            let turn = params["turn"] as? [String: Any]
            let status = turn?["status"] as? String
            var failure: String?
            if status == "failed" {
                failure = ((turn?["error"] as? [String: Any])?["message"] as? String) ?? error ?? "The reply stopped. Say it again."
            }
            if let id = turn?["id"] as? String {
                // Its start's answer may still come, and must not make it
                // the running turn again.
                finishedTurns.append(id)
                if finishedTurns.count > 8 { finishedTurns.removeFirst() }
            }
            runningTurn = nil
            error = nil
            output.events.append(.turnDone(error: failure, cache: nil))
        default:
            break
        }
        return output
    }
}

// MARK: OpenCode

/// `opencode serve`'s event stream (`GET /api/event`, server-sent events,
/// one JSON object a `data:` line), for the call's one session: its
/// executions (one per prompt: `session.execution.started`, then
/// `succeeded`, `failed` or `interrupted`), the reply's words as they come
/// (`session.text.delta`), and its tool calls (`session.tool.input.started`
/// names one, `session.tool.called` carries its input). Wortel's tools come
/// as `wortel_<tool>`; OpenCode's own `read` (`VoiceMindLaunch.
/// openCodePermission`) is no tool of the call's and is left out. Every
/// other session's events, and every other kind, are nothing. Read from
/// OpenCode 2.4.3's own API description (`/openapi.json`) and its output
/// (2026-12-14).
struct OpenCodeEventParser {
    /// The call's session; nil until it is made, and nothing counts.
    var session: String?
    private var nextKey = 0
    /// Wortel's tool calls of this turn, by OpenCode's id for them.
    private var tools: [String: Int] = [:]
    private var joiner = VoiceMindJoiner()
    /// A prompt's execution has started and not ended: what `interrupt`
    /// can stop (one asked for before is lost).
    private(set) var running = false
    /// Executions started so far: which one a stop was meant for.
    private(set) var executions = 0

    static let toolPrefix = "\(VoiceMindLaunch.serverName)_"

    mutating func parse(_ event: [String: Any]) -> [VoiceMindEvent] {
        guard let session, let type = event["type"] as? String, let data = event["data"] as? [String: Any],
              data["sessionID"] as? String == session else { return [] }
        switch type {
        case "session.execution.started":
            running = true
            executions += 1
            joiner.turnStarts()
            tools = [:]
            return []
        case "session.text.started":
            joiner.blockStarts()
            return []
        case "session.text.delta":
            guard let delta = data["delta"] as? String else { return [] }
            let text = joiner.join(delta)
            return text.isEmpty ? [] : [.text(text)]
        case "session.tool.input.started":
            guard let name = data["name"] as? String, name.hasPrefix(Self.toolPrefix), let id = data["id"] as? String else { return [] }
            nextKey += 1
            tools[id] = nextKey
            joiner.blockStarts()
            return [.toolStarted(key: nextKey, id: id, name: String(name.dropFirst(Self.toolPrefix.count)))]
        case "session.tool.called":
            guard let id = data["id"] as? String, let key = tools.removeValue(forKey: id) else { return [] }
            return [.toolInput(key: key, input: data["input"] as? [String: Any])]
        case "session.execution.succeeded", "session.execution.interrupted":
            running = false
            tools = [:]
            return [.turnDone(error: nil, cache: nil)]
        case "session.execution.failed":
            running = false
            tools = [:]
            let message = ((data["error"] as? [String: Any])?["message"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            return [.turnDone(error: message ?? "The reply stopped. Say it again.", cache: nil)]
        default:
            return []
        }
    }

    /// One line of the event stream: its event, or nil for anything else
    /// (a comment, a blank, an `event:` or `id:` line).
    static func event(inLine line: String) -> [String: Any]? {
        guard line.hasPrefix("data:") else { return nil }
        let json = line.dropFirst(5).drop { $0 == " " }
        return try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
    }
}

/// `gemini --acp`: the Agent Client Protocol, JSON-RPC 2.0 a line each way
/// over stdio. The reply's words come as `session/update` notifications
/// (`agent_message_chunk`), Wortel's tool calls as `tool_call` updates
/// (`toolCallId` is `mcp_wortel_<tool>__call_<n>`), and the turn's end as
/// the response to `session/prompt` (`stopReason`: `end_turn`, or
/// `cancelled` after `session/cancel`). Its thoughts, usage, command list
/// and every tool of its own are nothing here.
///
/// A `tool_call` carries no input (only a title with the arguments cut
/// short for display), and the call Gemini CLI then makes over the tool
/// server carries no tool-use id either, so a block has neither:
/// `VoiceMindEngine.knowsToolInput` is false and the call
/// (`VoiceBrain.turnOf`) matches an acting call to the wanted turn's block
/// by its tool alone. The update is
/// sent before the call is made (read from 0.73.0's code and measured:
/// the block always led the call). Read from Gemini CLI 0.73.0's output
/// (2026-12-14).
struct GeminiACPParser {
    /// The call's session; nil until `session/new` has answered.
    var session: String?
    /// The id of the `session/prompt` request being answered, nil between.
    var prompt: Int?
    private var nextKey = 0
    private var seen: Set<String> = []
    private var joiner = VoiceMindJoiner()

    /// A prompt is sent: its response is the turn's end.
    mutating func promptSent(id: Int) {
        prompt = id
        seen = []
        joiner.turnStarts()
    }

    mutating func parse(_ message: [String: Any]) -> [VoiceMindEvent] {
        if message["method"] as? String == "session/update" {
            guard let params = message["params"] as? [String: Any],
                  params["sessionId"] as? String == session,
                  let update = params["update"] as? [String: Any],
                  let kind = update["sessionUpdate"] as? String else { return [] }
            switch kind {
            case "agent_message_chunk":
                guard let content = update["content"] as? [String: Any], content["type"] as? String == "text",
                      let text = content["text"] as? String else { return [] }
                let joined = joiner.join(text)
                return joined.isEmpty ? [] : [.text(joined)]
            case "tool_call":
                guard let id = update["toolCallId"] as? String, let name = VoiceMindLaunch.geminiTool(callID: id),
                      seen.insert(id).inserted else { return [] }
                nextKey += 1
                joiner.blockStarts()
                return [.toolStarted(key: nextKey, id: nil, name: name)]
            default:
                return []
            }
        }
        // A response: only the prompt's ends a turn.
        guard message["method"] == nil, let id = message["id"] as? Int, id == prompt else { return [] }
        prompt = nil
        if let error = message["error"] as? [String: Any] {
            let text = (error["message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return [.turnDone(error: text.isEmpty ? "The reply stopped. Say it again." : String(text.prefix(300)), cache: nil)]
        }
        let reason = (message["result"] as? [String: Any])?["stopReason"] as? String
        switch reason {
        case "max_tokens", "max_turn_requests": return [.turnDone(error: "The reply was cut off. Ask again for a shorter answer.", cache: nil)]
        case "refusal": return [.turnDone(error: "The model wouldn\u{2019}t reply to that. Put it another way.", cache: nil)]
        default: return [.turnDone(error: nil, cache: nil)]
        }
    }
}

/// The turns of an engine that takes one at a time (Pi, Codex, OpenCode, Gemini CLI), held in
/// the order they were sent, so the call sees each end once and in order,
/// as `claude`, which queues them itself, has them.
struct VoiceMindQueue {
    private(set) var waiting: [String] = []
    private(set) var running = false
    /// A stop asked for before the running turn could be stopped (Codex's
    /// turn id not yet known).
    var stopWanted = false

    /// The text to start now, or nil when it waits behind the running one.
    mutating func send(_ text: String) -> String? {
        guard !running else {
            waiting.append(text)
            return nil
        }
        running = true
        return text
    }

    /// Whether there is a running turn to stop.
    mutating func interrupt() -> Bool {
        guard running else { return false }
        stopWanted = true
        return true
    }

    /// The running turn ended: the next to start, if one waits.
    mutating func finished() -> String? {
        stopWanted = false
        guard !waiting.isEmpty else {
            running = false
            return nil
        }
        return waiting.removeFirst()
    }
}

/// Whether Pi has started reading input, and what to do with a prompt
/// meanwhile. Pi in RPC mode reads nothing until every extension's
/// `session_start` has returned (1.9.0 and 1.10.0, 2026-12-14), and an
/// extension that waits there for an answer keeps it from ever reading, so
/// a prompt written at the start sits in the pipe, unread, for as long as
/// that lasts. Held until Pi answers a probe (`VoiceMindLaunch.piReadyProbe`),
/// and given up on when it doesn't in time.
struct PiStartGate {
    enum Action: Equatable {
        /// Write it now.
        case write(String)
        /// It waits for Pi.
        case hold
        /// Pi never started: the turn ends with words to say.
        case fail
    }

    private(set) var isReady = false
    private(set) var hasFailed = false
    private(set) var held: String?

    mutating func prompt(_ text: String) -> Action {
        if hasFailed { return .fail }
        guard isReady else {
            held = text
            return .hold
        }
        return .write(text)
    }

    /// Pi answered the probe: the prompt held, if any, to write now.
    mutating func becameReady() -> String? {
        guard !isReady, !hasFailed else { return nil }
        isReady = true
        defer { held = nil }
        return held
    }

    /// Pi didn't answer in time. True when this is what ended the wait.
    mutating func gaveUp() -> Bool {
        guard !isReady, !hasFailed else { return false }
        hasFailed = true
        held = nil
        return true
    }
}
