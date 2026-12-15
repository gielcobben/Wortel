import Foundation
import Network

/// The call's tools (`VoiceBrain.tools`: asking the agent, checking on it,
/// searching the call, hanging up and the like), served to
/// the process that is the voice (`VoiceBrain`, `VoiceMind`: Claude Code,
/// Pi, Codex, OpenCode or Gemini CLI) as an MCP server over HTTP on 127.0.0.1, for the length of
/// a call. The tools themselves
/// stay the call's (`onTool`): this only carries the calls in and the
/// results out.
///
/// Only the loopback interface, a port of the system's choosing, and a
/// random token the process is given in its MCP config: another program on
/// the Mac that finds the port can't type into the session.
///
/// Plain JSON answers, one per request, the connection closed after each:
/// MCP's streamable HTTP allows that, and nothing here needs a stream. A GET
/// (the optional server-to-client stream) is refused with 405, which the
/// spec also allows. Verified with `claude` 2.1.345 (2026-12-11), Pi
/// 1.10.0 and Codex 0.174.0 (2026-12-14): each connects, lists the tools
/// and calls them. Codex probes with `server/discover` before
/// `initialize`, and opens the GET stream once (refused, it carries on).
///
/// Main thread: the listener and its connections run on the main queue.
/// Requests are a few hundred bytes, a handful a turn.
@available(macOS 26.0, *)
@MainActor
final class VoiceToolServer {
    /// A tool call: its name, its input, and the id of the `tool_use` block
    /// it comes from in the mind's stream (`toolUseId`), answered with the
    /// text of its result.
    var onTool: ((String, [String: Any], String?) async -> String)?

    let token = UUID().uuidString + UUID().uuidString
    private var listener: NWListener?
    private(set) var port: UInt16 = 0

    /// Starts listening; returns once the port is known.
    func start() async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
        let listener = try NWListener(using: parameters)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated { self?.accept(connection) }
        }
        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            let once = Once()
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if once.claim() { continuation.resume(returning: listener.port?.rawValue ?? 0) }
                case .failed(let error):
                    if once.claim() { continuation.resume(throwing: error) }
                default:
                    break
                }
            }
            listener.start(queue: .main)
        }
        guard port != 0 else { throw VoiceCallError("The call's tools couldn't get a port. Call again.") }
        self.port = port
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    /// Where the server is.
    var url: String { "http://127.0.0.1:\(port)/mcp" }

    /// The `--mcp-config` Claude Code is started with.
    var mcpConfig: String {
        let config: [String: Any] = ["mcpServers": [Self.name: [
            "type": "http",
            "url": url,
            "headers": ["Authorization": "Bearer \(token)"],
        ]]]
        let data = (try? JSONSerialization.data(withJSONObject: config)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    static let name = VoiceMindLaunch.serverName

    // MARK: HTTP

    private func accept(_ connection: NWConnection) {
        connection.start(queue: .main)
        receive(on: connection, buffer: Data())
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, complete, error in
            MainActor.assumeIsolated {
                guard let self else { return connection.cancel() }
                var buffer = buffer
                if let data { buffer.append(data) }
                if Request.hasBadLength(buffer) {
                    self.reply(connection, status: "400 Bad Request")
                } else if let request = Request(buffer) {
                    self.handle(request, on: connection)
                } else if complete || error != nil || buffer.count > 1_000_000 {
                    connection.cancel()
                } else {
                    self.receive(on: connection, buffer: buffer)
                }
            }
        }
    }

    private func handle(_ request: Request, on connection: NWConnection) {
        guard request.headers["authorization"] == "Bearer \(token)" else {
            return reply(connection, status: "401 Unauthorized")
        }
        guard request.method == "POST" else {
            return reply(connection, status: "405 Method Not Allowed")
        }
        guard let message = try? JSONSerialization.jsonObject(with: request.body) as? [String: Any],
              let method = message["method"] as? String else {
            return reply(connection, status: "400 Bad Request")
        }
        // A notification (no id) is acknowledged without a body.
        guard let id = message["id"] else {
            return reply(connection, status: "202 Accepted")
        }
        let params = message["params"] as? [String: Any] ?? [:]
        Task { @MainActor in
            let result = await self.answer(method, params)
            let payload: [String: Any] = ["jsonrpc": "2.0", "id": id, "result": result]
            let body = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data()
            self.reply(connection, status: "200 OK", json: body)
        }
    }

    private func answer(_ method: String, _ params: [String: Any]) async -> [String: Any] {
        switch method {
        case "initialize":
            return [
                "protocolVersion": params["protocolVersion"] as? String ?? "2025-06-18",
                "capabilities": ["tools": [:] as [String: Any]],
                "serverInfo": ["name": Self.name, "version": "1"],
            ]
        case "tools/list":
            let tools = VoiceBrain.tools.map { tool -> [String: Any] in
                ["name": tool["name"] ?? "", "description": tool["description"] ?? "",
                 "inputSchema": tool["input_schema"] ?? ["type": "object"]]
            }
            return ["tools": tools]
        case "tools/call":
            let name = params["name"] as? String ?? ""
            let input = params["arguments"] as? [String: Any] ?? [:]
            let text = await onTool?(name, input, Self.toolUseId(params)) ?? "The call has ended."
            return ["content": [["type": "text", "text": text]], "isError": false]
        default:
            // `ping`, and `server/discover`, which `claude` sends first:
            // an empty result is what both expect.
            return [:]
        }
    }

    /// The id of the stream's `tool_use` block a `tools/call` comes from:
    /// `claude` sends it as `_meta["claudecode/toolUseId"]`, the same id
    /// as the block's in its stream (seen 2026-12-11, `claude` 2.1.346:
    /// "toolu_01Sf…" in both); Codex as `_meta["callId"]`, its
    /// `mcpToolCall` item's id (seen 2026-12-14, Codex 0.174.0: "exec-…" in
    /// both). Pi sends none (1.10.0: only a `progressToken`). Nil when it
    /// isn't there.
    static func toolUseId(_ params: [String: Any]) -> String? {
        let meta = params["_meta"] as? [String: Any]
        let id = (meta?["claudecode/toolUseId"] as? String) ?? (meta?["callId"] as? String)
        return id.flatMap { $0.isEmpty ? nil : $0 }
    }

    private func reply(_ connection: NWConnection, status: String, json: Data? = nil) {
        var head = "HTTP/1.1 \(status)\r\nContent-Length: \(json?.count ?? 0)\r\nConnection: close\r\n"
        if json != nil { head += "Content-Type: application/json\r\n" }
        var data = Data((head + "\r\n").utf8)
        if let json { data.append(json) }
        connection.send(content: data, completion: .contentProcessed { _ in connection.cancel() })
    }

    /// The start's continuation is resumed once, whichever state comes first.
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func claim() -> Bool { lock.withLock { defer { done = true }; return !done } }
    }

    /// One HTTP request, once all of it has arrived.
    private struct Request {
        let method: String
        let headers: [String: String]
        let body: Data

        /// A tool call's arguments are a sentence or two; a megabyte is ample.
        static let largestBody = 1_000_000

        /// Headers in, with a length that is no number, negative or too
        /// large: refused at once, not waited on (`receive`).
        static func hasBadLength(_ data: Data) -> Bool {
            guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return false }
            let head = String(decoding: data[..<end.lowerBound], as: UTF8.self)
            for line in head.components(separatedBy: "\r\n").dropFirst() {
                guard let colon = line.firstIndex(of: ":"),
                      line[..<colon].lowercased() == "content-length" else { continue }
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                guard let length = Int(value) else { return true }
                return !(0...largestBody).contains(length)
            }
            return false
        }

        init?(_ data: Data) {
            guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
            let head = String(decoding: data[..<end.lowerBound], as: UTF8.self)
            var lines = head.components(separatedBy: "\r\n")
            guard !lines.isEmpty else { return nil }
            let requestLine = lines.removeFirst().split(separator: " ")
            var headers: [String: String] = [:]
            for line in lines {
                guard let colon = line.firstIndex(of: ":") else { continue }
                headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
            // Any process on this Mac can reach the port: a negative length
            // crashed `prefix`. Refused with a 400 before the token is
            // checked (`hasBadLength`); never read here.
            guard let length = Int(headers["content-length"] ?? "0"), (0...Self.largestBody).contains(length)
            else { return nil }
            let body = data[end.upperBound...]
            guard body.count >= length else { return nil }
            self.method = requestLine.first.map(String.init) ?? ""
            self.headers = headers
            self.body = Data(body.prefix(length))
        }
    }
}
