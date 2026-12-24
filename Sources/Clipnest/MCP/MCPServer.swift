import Foundation

/// MCP server over stdio: `Clipnest --mcp`.
/// Reads the history database read-only. Every call is refused unless the user turned MCP on in Settings.
enum MCPServer {
    private static let defaults = UserDefaults.standard
    nonisolated(unsafe) private static var stdioClient: String?

    private static let supportedVersions = ["2024-11-05", "2025-03-26", "2025-06-18"]

    static var enabled: Bool { defaults.bool(forKey: "mcpEnabled") }
    static var writeAllowed: Bool { enabled && defaults.bool(forKey: "mcpAllowWrite") }

    /// stdio transport (used by Claude Desktop, which launches servers as processes).
    static func run() -> Never {
        while let line = readLine(strippingNewline: true) {
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            guard let data = line.data(using: .utf8),
                  let msg = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                sendError(id: NSNull(), code: -32700, message: "Parse error")
                continue
            }
            if (msg["method"] as? String) == "initialize" {
                stdioClient = clientName(msg)
                recordClient(stdioClient!)
            }
            if let response = process(msg, client: stdioClient) { send(response) }
        }
        exit(0)
    }

    // MARK: Clients (shared with the app through UserDefaults)

    /// Allowed clients and when they were last seen.
    static var clients: [String: Date] { defaults.dictionary(forKey: "mcpClients") as? [String: Date] ?? [:] }

    static func isApproved(_ name: String) -> Bool { clients[name] != nil }

    static func recordClient(_ name: String) {
        var c = clients
        c[name] = Date()
        defaults.set(c, forKey: "mcpClients")
    }

    static func removeClient(_ name: String) {
        var c = clients
        c[name] = nil
        defaults.set(c, forKey: "mcpClients")
    }

    static func clientName(_ msg: [String: Any]) -> String {
        let info = (msg["params"] as? [String: Any])?["clientInfo"] as? [String: Any]
        let name = (info?["title"] as? String) ?? (info?["name"] as? String) ?? ""
        return name.isEmpty ? "Неизвестное приложение" : name
    }

    // MARK: JSON-RPC

    /// Handles one JSON-RPC message; returns the response, or nil for notifications.
    static func process(_ msg: [String: Any], client: String?) -> [String: Any]? {
        let method = msg["method"] as? String ?? ""
        let params = msg["params"] as? [String: Any] ?? [:]
        guard let id = msg["id"] else { return nil } // notification (e.g. notifications/initialized)

        switch method {
        case "initialize":
            let requested = params["protocolVersion"] as? String ?? ""
            return reply(id, [
                "protocolVersion": supportedVersions.contains(requested) ? requested : supportedVersions.last!,
                "capabilities": ["tools": [String: Any]()],
                "serverInfo": ["name": "clipnest", "title": "Clipnest clipboard history", "version": "1.0"],
                "instructions": "Clipboard history of this Mac (local). Use search_clipboard or list_recent to find items, get_item for full content. Passwords and excluded apps are never stored.",
            ])
        case "ping":
            return reply(id, [String: Any]())
        case "tools/list":
            return reply(id, ["tools": MCPTools.definitions()])
        case "tools/call":
            let name = params["name"] as? String ?? ""
            let args = params["arguments"] as? [String: Any] ?? [:]
            if let client { recordClient(client) }
            return reply(id, MCPTools.call(name, args, client: client))
        default:
            return errorResponse(id: id, code: -32601, message: "Method not found: \(method)")
        }
    }

    private static func reply(_ id: Any, _ result: Any) -> [String: Any] {
        ["jsonrpc": "2.0", "id": id, "result": result]
    }

    static func errorResponse(id: Any?, code: Int, message: String) -> [String: Any] {
        ["jsonrpc": "2.0", "id": id ?? NSNull(), "error": ["code": code, "message": message]]
    }

    private static func sendError(id: Any, code: Int, message: String) {
        send(errorResponse(id: id, code: code, message: message))
    }

    private static func send(_ obj: [String: Any]) {
        guard var data = try? JSONSerialization.data(withJSONObject: obj, options: [.withoutEscapingSlashes]) else { return }
        data.append(0x0A)
        FileHandle.standardOutput.write(data)
    }
}
