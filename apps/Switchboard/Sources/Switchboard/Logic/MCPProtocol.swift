import Foundation

// The protocol half of the local MCP server: HTTP parsing, access checks and JSON-RPC. No sockets and
// no app state, so all of it can be tested. Speaks both the handshake-era revisions
// (2025-03-26 … 2025-11-25) and the stateless 2026-07-28 revision, tools only, plain JSON replies.

struct HTTPRequest {
    var method: String
    var path: String
    /// Header names are lower-cased.
    var headers: [String: String]
    var body: Data
}

struct HTTPResponse {
    var status: Int
    var body: Data = Data()
    var headers: [String: String] = [:]

    static func json(_ object: Any, status: Int = 200) -> HTTPResponse {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data("{}".utf8)
        return HTTPResponse(status: status, body: data, headers: ["Content-Type": "application/json"])
    }

    func serialized() -> Data {
        let reasons = [200: "OK", 202: "Accepted", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found",
                       405: "Method Not Allowed", 411: "Length Required", 413: "Content Too Large", 431: "Request Header Fields Too Large"]
        var head = "HTTP/1.1 \(status) \(reasons[status] ?? "Status")\r\n"
        for (k, v) in headers.sorted(by: { $0.key < $1.key }) { head += "\(k): \(v)\r\n" }
        head += "Content-Length: \(body.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
        return Data(head.utf8) + body
    }
}

enum HTTPParser {
    enum Outcome {
        case incomplete
        case request(HTTPRequest)
        case failure(Int)
    }

    static let maxHead = 32 * 1024
    static let maxBody = 1024 * 1024

    static func parse(_ data: Data) -> Outcome {
        let bytes = Data(data)   // indices from zero
        guard let split = bytes.range(of: Data("\r\n\r\n".utf8)) else {
            return bytes.count > maxHead ? .failure(431) : .incomplete
        }
        guard split.lowerBound <= maxHead, let head = String(data: bytes[0..<split.lowerBound], encoding: .utf8) else { return .failure(431) }
        var lines = head.components(separatedBy: "\r\n")
        let first = lines.removeFirst().split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard first.count == 3, first[2].hasPrefix("HTTP/1.") else { return .failure(400) }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { return .failure(400) }
            let name = line[line.startIndex..<colon].lowercased()
            // Repeated headers could be read differently by different code: refuse them.
            guard !name.isEmpty, !name.contains(" "), headers[name] == nil else { return .failure(400) }
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        if headers["transfer-encoding"] != nil { return .failure(411) }
        var length = 0
        if let raw = headers["content-length"] {
            guard let n = Int(raw), n >= 0 else { return .failure(400) }
            length = n
        }
        if length > maxBody { return .failure(413) }
        let body = bytes[split.upperBound...]
        if body.count < length { return .incomplete }
        let path = first[1].split(separator: "?", maxSplits: 1).first.map(String.init) ?? first[1]
        return .request(HTTPRequest(method: first[0], path: path, headers: headers, body: Data(body.prefix(length))))
    }
}

struct MCPToolResult {
    var text: String
    var isError: Bool = false
}

struct MCPTool {
    var name: String
    var description: String
    var schema: [String: Any]
    var readOnly: Bool
}

final class MCPProtocol {
    static let handshakeVersions = ["2025-11-25", "2025-06-18", "2025-03-26"]
    static let modernVersions = ["2026-07-28"]
    static let endpoint = "/mcp"

    private static let versionKey = "io.modelcontextprotocol/protocolVersion"
    private static let capabilitiesKey = "io.modelcontextprotocol/clientCapabilities"
    private static let clientKey = "io.modelcontextprotocol/clientInfo"
    private static let serverKey = "io.modelcontextprotocol/serverInfo"

    let token: String
    let port: Int
    let serverVersion: String
    let tools: [MCPTool]
    /// Runs a tool and calls back once, on any thread. The third argument names the calling app, if it said.
    let call: (String, [String: Any], String, @escaping (MCPToolResult) -> Void) -> Void

    init(token: String, port: Int, serverVersion: String, tools: [MCPTool],
         call: @escaping (String, [String: Any], String, @escaping (MCPToolResult) -> Void) -> Void) {
        self.token = token
        self.port = port
        self.serverVersion = serverVersion
        self.tools = tools
        self.call = call
    }

    private var serverInfo: [String: Any] { ["name": "switchboard", "title": "Switchboard", "version": serverVersion] }
    private let instructions = "Switchboard is a macOS menu-bar launcher. List actions before running or changing them. Creating, changing or deleting an action, and running one marked for confirmation, waits for the user's approval on their Mac; if they decline, don't retry."

    static func constantTimeEquals(_ a: String, _ b: String) -> Bool {
        let x = Array(a.utf8), y = Array(b.utf8)
        var diff = x.count ^ y.count
        for i in 0..<max(x.count, y.count) { diff |= Int(i < x.count ? x[i] : 0) ^ Int(i < y.count ? y[i] : 0) }
        return diff == 0
    }

    /// Checks made before the body is looked at. nil = allowed.
    func refusal(_ r: HTTPRequest) -> HTTPResponse? {
        // Web pages always send Origin on such requests; assistants don't. Host stops DNS rebinding.
        if r.headers["origin"] != nil { return HTTPResponse(status: 403) }
        let host = r.headers["host"]?.lowercased() ?? ""
        guard ["127.0.0.1:\(port)", "localhost:\(port)"].contains(host) else { return HTTPResponse(status: 403) }
        let auth = r.headers["authorization"] ?? ""
        guard !token.isEmpty, auth.lowercased().hasPrefix("bearer "),
              MCPProtocol.constantTimeEquals(String(auth.dropFirst(7)).trimmingCharacters(in: .whitespaces), token) else {
            return HTTPResponse(status: 401, headers: ["WWW-Authenticate": "Bearer"])
        }
        guard r.path == MCPProtocol.endpoint else { return HTTPResponse(status: 404) }
        guard r.method == "POST" else { return HTTPResponse(status: 405, headers: ["Allow": "POST"]) }
        return nil
    }

    func handle(_ r: HTTPRequest, reply: @escaping (HTTPResponse) -> Void) {
        if let no = refusal(r) { reply(no); return }
        guard let top = try? JSONSerialization.jsonObject(with: r.body) else {
            reply(error(-32700, "Parse error", id: nil, status: 400)); return
        }
        guard let msg = top as? [String: Any], msg["jsonrpc"] as? String == "2.0" else {
            reply(error(-32600, "Invalid request", id: nil, status: 400)); return
        }
        guard let method = msg["method"] as? String else {
            // A response to something we never asked.
            reply(HTTPResponse(status: msg["result"] != nil || msg["error"] != nil ? 202 : 400)); return
        }
        guard let id = msg["id"], !(id is NSNull) else { reply(HTTPResponse(status: 202)); return }
        let params = msg["params"] as? [String: Any] ?? [:]
        let meta = params["_meta"] as? [String: Any] ?? [:]
        let header = r.headers["mcp-protocol-version"]

        // The 2026-07-28 revision describes itself in every request; older clients shake hands first.
        let modern = method != "initialize" && (meta[MCPProtocol.versionKey] != nil || method == "server/discover" || header.map { !MCPProtocol.handshakeVersions.contains($0) } ?? false)
        if modern {
            if let bad = modernProblem(method: method, params: params, meta: meta, headers: r.headers, id: id) { reply(bad); return }
        }
        func finish(_ result: [String: Any], cacheable: Bool = false) {
            var out = result
            if modern {
                out["resultType"] = "complete"
                out["_meta"] = [MCPProtocol.serverKey: serverInfo]
                if cacheable { out["ttlMs"] = 0; out["cacheScope"] = "private" }
            }
            reply(.json(["jsonrpc": "2.0", "id": id, "result": out]))
        }

        switch method {
        case "initialize" where !modern:
            let asked = params["protocolVersion"] as? String ?? ""
            let version = MCPProtocol.handshakeVersions.contains(asked) ? asked : MCPProtocol.handshakeVersions[0]
            finish(["protocolVersion": version, "capabilities": ["tools": [String: Any]()], "serverInfo": serverInfo, "instructions": instructions])
        case "server/discover":
            finish(["supportedVersions": MCPProtocol.modernVersions, "capabilities": ["tools": [String: Any]()], "instructions": instructions], cacheable: true)
        case "ping" where !modern:
            finish([:])
        case "tools/list":
            finish(["tools": tools.map { t -> [String: Any] in
                ["name": t.name, "description": t.description, "inputSchema": t.schema,
                 "annotations": ["readOnlyHint": t.readOnly, "openWorldHint": false]]
            }], cacheable: true)
        case "tools/call":
            guard let name = params["name"] as? String, tools.contains(where: { $0.name == name }) else {
                reply(error(-32602, "Unknown tool", id: id, status: 200)); return
            }
            let client = (meta[MCPProtocol.clientKey] as? [String: Any])?["name"] as? String
            call(name, params["arguments"] as? [String: Any] ?? [:], client ?? "") { r in
                finish(["content": [["type": "text", "text": r.text]], "isError": r.isError])
            }
        default:
            reply(error(-32601, "Method not found", id: id, status: modern ? 404 : 200))
        }
    }

    private func modernProblem(method: String, params: [String: Any], meta: [String: Any], headers: [String: String], id: Any) -> HTTPResponse? {
        guard let version = meta[MCPProtocol.versionKey] as? String, meta[MCPProtocol.capabilitiesKey] != nil else {
            return error(-32602, "params._meta must carry the protocol version and client capabilities", id: id, status: 400)
        }
        guard headers["mcp-protocol-version"] == version else {
            return error(-32020, "MCP-Protocol-Version header does not match the request", id: id, status: 400)
        }
        guard headers["mcp-method"] == method else {
            return error(-32020, "Mcp-Method header does not match the request", id: id, status: 400)
        }
        if method == "tools/call", let name = params["name"] as? String, headers["mcp-name"] != name {
            return error(-32020, "Mcp-Name header does not match the request", id: id, status: 400)
        }
        guard MCPProtocol.modernVersions.contains(version) else {
            return error(-32022, "Unsupported protocol version", id: id, status: 400,
                         data: ["supported": MCPProtocol.modernVersions, "requested": version])
        }
        return nil
    }

    private func error(_ code: Int, _ message: String, id: Any?, status: Int, data: [String: Any]? = nil) -> HTTPResponse {
        var e: [String: Any] = ["code": code, "message": message]
        if let d = data { e["data"] = d }
        return .json(["jsonrpc": "2.0", "id": id ?? NSNull(), "error": e], status: status)
    }

    /// Headers the stdio bridge has to add for a message it forwards.
    static func bridgeHeaders(for message: Data) -> [String: String] {
        guard let msg = (try? JSONSerialization.jsonObject(with: message)) as? [String: Any] else { return [:] }
        let params = msg["params"] as? [String: Any] ?? [:]
        guard let version = (params["_meta"] as? [String: Any])?[versionKey] as? String else { return [:] }
        var h = ["MCP-Protocol-Version": version, "Mcp-Method": msg["method"] as? String ?? ""]
        if msg["method"] as? String == "tools/call", let n = params["name"] as? String { h["Mcp-Name"] = n }
        return h
    }
}
