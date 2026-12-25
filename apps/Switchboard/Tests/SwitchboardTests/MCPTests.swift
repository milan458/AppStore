import XCTest
@testable import Switchboard

final class MCPTests: XCTestCase {
    private var calls: [String] = []

    private func server() -> MCPProtocol {
        MCPProtocol(token: "secret", port: 8377, serverVersion: "1.2.0",
                    tools: [MCPTool(name: "list_actions", description: "d", schema: ["type": "object"], readOnly: true)]) { name, _, client, done in
            self.calls.append(name + "/" + client)
            done(MCPToolResult(text: "ok"))
        }
    }

    private func send(_ body: String, method: String = "POST", path: String = "/mcp", headers: [String: String] = [:], drop: String? = nil) -> (Int, [String: Any]) {
        var h = ["host": "127.0.0.1:8377", "authorization": "Bearer secret"].merging(headers) { $1 }
        if let d = drop { h[d] = nil }
        var out: HTTPResponse?
        server().handle(HTTPRequest(method: method, path: path, headers: h, body: Data(body.utf8))) { out = $0 }
        let r = out ?? HTTPResponse(status: 0)
        return (r.status, (try? JSONSerialization.jsonObject(with: r.body)) as? [String: Any] ?? [:])
    }

    private func result(_ r: (Int, [String: Any])) -> [String: Any] { r.1["result"] as? [String: Any] ?? [:] }
    private func code(_ r: (Int, [String: Any])) -> Int? { (r.1["error"] as? [String: Any])?["code"] as? Int }

    func testAccess() {
        let ping = #"{"jsonrpc":"2.0","id":1,"method":"ping"}"#
        XCTAssertEqual(send(ping).0, 200)
        XCTAssertEqual(send(ping, drop: "authorization").0, 401)
        XCTAssertEqual(send(ping, headers: ["authorization": "Bearer secre"]).0, 401)
        XCTAssertEqual(send(ping, headers: ["authorization": "secret"]).0, 401)
        XCTAssertEqual(send(ping, headers: ["origin": "https://evil.example"]).0, 403)
        XCTAssertEqual(send(ping, headers: ["host": "evil.example:8377"]).0, 403)
        XCTAssertEqual(send(ping, method: "GET").0, 405)
        XCTAssertEqual(send(ping, path: "/").0, 404)
        XCTAssertEqual(code(send("{")), -32700)
        XCTAssertEqual(code(send("[]")), -32600)
    }

    func testHandshakeClient() {
        let r = send(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{}}}"#)
        XCTAssertEqual(result(r)["protocolVersion"] as? String, "2025-06-18")
        XCTAssertEqual(result(send(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"1999"}}"#))["protocolVersion"] as? String, "2025-11-25")
        XCTAssertEqual(send(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#).0, 202)
        let list = send(#"{"jsonrpc":"2.0","id":"a","method":"tools/list"}"#, headers: ["mcp-protocol-version": "2025-06-18"])
        XCTAssertEqual((result(list)["tools"] as? [Any])?.count, 1)
        XCTAssertNil(result(list)["resultType"])
        XCTAssertEqual(list.1["id"] as? String, "a")
        XCTAssertEqual(code(send(#"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"nope"}}"#)), -32602)
        XCTAssertEqual(code(send(#"{"jsonrpc":"2.0","id":2,"method":"nope"}"#)), -32601)
    }

    func testStatelessClient() {
        func body(_ method: String, _ version: String = "2026-07-28", _ extra: String = "") -> String {
            #"{"jsonrpc":"2.0","id":1,"method":"\#(method)","params":{\#(extra)"_meta":{"io.modelcontextprotocol/protocolVersion":"\#(version)","io.modelcontextprotocol/clientCapabilities":{},"io.modelcontextprotocol/clientInfo":{"name":"Tester"}}}}"#
        }
        func headers(_ method: String, _ version: String = "2026-07-28", name: String? = nil) -> [String: String] {
            var h = ["mcp-protocol-version": version, "mcp-method": method]
            h["mcp-name"] = name
            return h
        }
        let d = result(send(body("server/discover"), headers: headers("server/discover")))
        XCTAssertEqual(d["supportedVersions"] as? [String], ["2026-07-28"])
        XCTAssertEqual(d["resultType"] as? String, "complete")
        XCTAssertEqual(d["cacheScope"] as? String, "private")
        let callBody = body("tools/call", "2026-07-28", #""name":"list_actions","#)
        XCTAssertEqual(send(callBody, headers: headers("tools/call", name: "list_actions")).0, 200)
        XCTAssertEqual(calls, ["list_actions/Tester"])
        XCTAssertEqual(code(send(callBody, headers: headers("tools/call", name: "other"))), -32020)
        XCTAssertEqual(code(send(body("tools/list"), headers: headers("tools/call"))), -32020)
        let bad = send(body("tools/list", "2099-01-01"), headers: headers("tools/list", "2099-01-01"))
        XCTAssertEqual(code(bad), -32022)
        XCTAssertEqual(bad.0, 400)
        XCTAssertEqual(send(body("ping"), headers: headers("ping")).0, 404)
        XCTAssertEqual(MCPProtocol.bridgeHeaders(for: Data(callBody.utf8)), ["MCP-Protocol-Version": "2026-07-28", "Mcp-Method": "tools/call", "Mcp-Name": "list_actions"])
    }

    func testHTTPParsing() {
        func parse(_ s: String) -> HTTPParser.Outcome { HTTPParser.parse(Data(s.utf8)) }
        guard case .request(let r) = parse("POST /mcp?x=1 HTTP/1.1\r\nHost: a\r\nContent-Length: 2\r\n\r\nhiEXTRA") else { return XCTFail() }
        XCTAssertEqual(r.path, "/mcp")
        XCTAssertEqual(r.headers["host"], "a")
        XCTAssertEqual(r.body, Data("hi".utf8))
        guard case .incomplete = parse("POST / HTTP/1.1\r\nContent-Length: 5\r\n\r\nhi") else { return XCTFail() }
        guard case .incomplete = parse("POST / HT") else { return XCTFail() }
        for (s, expected) in [("POST / HTTP/1.1\r\nContent-Length: 99999999\r\n\r\n", 413), ("POST / HTTP/1.1\r\nContent-Length: -1\r\n\r\n", 400),
                              ("POST / HTTP/1.1\r\nHost: a\r\nhost: b\r\n\r\n", 400), ("POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n", 411), ("junk\r\n\r\n", 400)] {
            guard case .failure(let c) = parse(s) else { XCTFail(s); continue }
            XCTAssertEqual(c, expected, s)
        }
        XCTAssertTrue(String(decoding: HTTPResponse.json(["a": 1]).serialized(), as: UTF8.self).hasSuffix("\r\n\r\n{\"a\":1}"))
    }
}
