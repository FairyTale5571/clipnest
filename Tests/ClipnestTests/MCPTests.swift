import XCTest
@testable import Clipnest

/// UserDefaults here belong to the test runner, not to the installed app.
@MainActor
final class MCPTests: StoreTestCase {
    private let keys = ["mcpEnabled", "mcpAllowWrite", "mcpClients", "mcpLastAccess", "mcpLastTool"]
    private let client = "Test Client"
    private var defaults: UserDefaults { .standard }

    override func setUp() async throws {
        try await super.setUp()
        try XCTSkipIf(Bundle.main.bundleIdentifier == "io.github.fairytale5571.clipnest", "would change the real settings")
        keys.forEach(defaults.removeObject)
        MCPTools.dataDir = dir
    }

    override func tearDown() async throws {
        keys.forEach(defaults.removeObject)
        MCPTools.dataDir = AppPaths.data
        try await super.tearDown()
    }

    private func call(_ tool: String, _ args: [String: Any] = [:]) -> (text: String, isError: Bool) {
        let msg: [String: Any] = ["jsonrpc": "2.0", "id": 1, "method": "tools/call",
                                  "params": ["name": tool, "arguments": args]]
        let result = MCPServer.process(msg, client: client)?["result"] as? [String: Any]
        let content = result?["content"] as? [[String: Any]]
        return (content?.first?["text"] as? String ?? "", result?["isError"] as? Bool ?? true)
    }

    // MARK: Tools

    func testEverythingIsRefusedWhileOff() throws {
        try add("секрет", to: makeStore())
        for tool in ["search_clipboard", "list_recent", "get_item", "list_pinboards", "copy_to_clipboard"] {
            let r = call(tool, ["query": "секрет", "text": "x"])
            XCTAssertTrue(r.isError, tool)
            XCTAssertFalse(r.text.contains("секрет"), tool)
        }
    }

    func testSearchAndGetItem() throws {
        let item = try add("Базы данных", to: makeStore())
        defaults.set(true, forKey: "mcpEnabled")
        XCTAssertTrue(call("search_clipboard", ["query": "базы"]).text.contains("Базы данных"))
        XCTAssertTrue(call("get_item", ["id": item.id.uuidString]).text.contains("Базы данных"))
        XCTAssertTrue(call("get_item", ["id": "нет"]).isError)
    }

    func testWritingNeedsItsOwnSwitch() {
        defaults.set(true, forKey: "mcpEnabled")
        XCTAssertTrue(call("copy_to_clipboard", ["text": "x"]).isError)
        XCTAssertFalse(MCPTools.definitions().contains { $0["name"] as? String == "copy_to_clipboard" })
    }

    // MARK: HTTP

    private func request(_ headers: String) -> HTTPRequest? {
        HTTPRequest.parse(Data("POST /mcp HTTP/1.1\r\n\(headers)\r\n\r\n".utf8))
    }

    func testOnlyLocalOriginAndHostAreAccepted() throws {
        for ok in ["Host: 127.0.0.1:47325", "Host: localhost:47325", "Host: [::1]:47325",
                   "Host: 127.0.0.1\r\nOrigin: http://localhost:3000"] {
            XCTAssertTrue(try XCTUnwrap(request(ok)).isFromThisMac, ok)
        }
        for bad in ["Host: evil.com", "Host: 127.0.0.1.evil.com", "Host: localhost.evil.com", "Host: localhost@evil.com",
                    "Host: 127.0.0.1\r\nOrigin: https://evil.com", "Host: 127.0.0.1\r\nOrigin: http://localhost.evil.com",
                    "Host: 127.0.0.1\r\nOrigin: null"] {
            XCTAssertFalse(try XCTUnwrap(request(bad)).isFromThisMac, bad)
        }
    }

    func testIncompleteBodyIsNotParsed() {
        XCTAssertNil(HTTPRequest.parse(Data("POST /mcp HTTP/1.1\r\nContent-Length: 5\r\n\r\nabc".utf8)))
        XCTAssertEqual(HTTPRequest.parse(Data("POST /mcp HTTP/1.1\r\nContent-Length: 3\r\n\r\nabc".utf8))?.body, Data("abc".utf8))
    }

    func testSessionsOverHTTP() async throws {
        try add("привет", to: makeStore())
        defaults.set(true, forKey: "mcpEnabled")
        MCPServer.recordClient(client) // already approved: no dialog
        let port = UInt16.random(in: 50_000...60_000)
        let server = MCPHTTPServer()
        server.start(port: port)
        defer { server.stop() }

        func post(_ body: String, _ headers: [String: String] = [:]) async throws -> (HTTPURLResponse, String) {
            var r = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/mcp")!)
            r.httpMethod = "POST"
            r.httpBody = Data(body.utf8)
            headers.forEach { r.setValue($1, forHTTPHeaderField: $0) }
            for attempt in 0... { // the listener needs a moment to start
                do {
                    let (data, response) = try await URLSession.shared.data(for: r)
                    return (response as! HTTPURLResponse, String(decoding: data, as: UTF8.self))
                } catch where attempt < 20 {
                    try await Task.sleep(for: .milliseconds(100))
                }
            }
            fatalError("unreachable")
        }

        let initialize = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"clientInfo":{"name":"Test Client"}}}"#
        let list = #"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"list_recent"}}"#

        let foreign = try await post(initialize, ["Origin": "https://evil.com"]).0.statusCode
        XCTAssertEqual(foreign, 403)
        let noSession = try await post(list).0.statusCode
        XCTAssertEqual(noSession, 400)
        let badSession = try await post(list, ["Mcp-Session-Id": "чужая"]).0.statusCode
        XCTAssertEqual(badSession, 404)

        let session = try await post(initialize).0
        XCTAssertEqual(session.statusCode, 200)
        let sid = try XCTUnwrap(session.value(forHTTPHeaderField: "Mcp-Session-Id"))
        let (ok, body) = try await post(list, ["Mcp-Session-Id": sid])
        XCTAssertEqual(ok.statusCode, 200)
        XCTAssertTrue(body.contains("привет"))
    }
}
