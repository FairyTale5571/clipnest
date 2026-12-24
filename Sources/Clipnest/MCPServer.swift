import AppKit
import Foundation

/// MCP server over stdio: `Clipnest --mcp`.
/// Reads the history database read-only. Every call is refused unless the user turned MCP on in Settings.
enum MCPServer {
    private static let defaults = UserDefaults.standard
    nonisolated(unsafe) private static var db: SQLite?
    nonisolated(unsafe) private static var stdioClient: String?

    private static let supportedVersions = ["2024-11-05", "2025-03-26", "2025-06-18"]
    private static let kinds = ClipKind.allCases.map(\.rawValue)

    static var enabled: Bool { defaults.bool(forKey: "mcpEnabled") }
    private static var writeAllowed: Bool { enabled && defaults.bool(forKey: "mcpAllowWrite") }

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

    private static func database() -> SQLite? {
        if db == nil {
            let path = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Clipnest/clipnest.sqlite").path
            db = try? SQLite(path: path, readOnly: true)
        }
        return db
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
            return reply(id, ["tools": toolDefinitions()])
        case "tools/call":
            let name = params["name"] as? String ?? ""
            let args = params["arguments"] as? [String: Any] ?? [:]
            if let client { recordClient(client) }
            return reply(id, callTool(name, args, client: client))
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

    // MARK: Tools

    private static func toolDefinitions() -> [[String: Any]] {
        let kindProp: [String: Any] = ["type": "string", "enum": kinds, "description": "Only items of this type."]
        let limitProp: [String: Any] = ["type": "integer", "minimum": 1, "maximum": 100, "description": "Max items (default 20)."]
        let readOnly: [String: Any] = ["readOnlyHint": true, "openWorldHint": false]

        var tools: [[String: Any]] = [
            [
                "name": "search_clipboard",
                "title": "Search clipboard history",
                "description": "Case-insensitive substring search over clipboard history text, source app names and file names. Newest and pinned items first.",
                "inputSchema": ["type": "object",
                                "properties": ["query": ["type": "string", "description": "Text to find."],
                                               "kind": kindProp, "limit": limitProp],
                                "required": ["query"]],
                "annotations": readOnly,
            ],
            [
                "name": "list_recent",
                "title": "List recent clipboard items",
                "description": "Latest clipboard items (pinned first), optionally filtered by type, pinboard or pinned state.",
                "inputSchema": ["type": "object",
                                "properties": ["kind": kindProp, "limit": limitProp,
                                               "pinboard": ["type": "string", "description": "Pinboard name."],
                                               "pinned_only": ["type": "boolean", "description": "Only items pinned to the top."]]],
                "annotations": readOnly,
            ],
            [
                "name": "get_item",
                "title": "Get clipboard item",
                "description": "Full content of one clipboard item by id: whole text, file paths, or the image itself.",
                "inputSchema": ["type": "object",
                                "properties": ["id": ["type": "string", "description": "Item id from search/list results."]],
                                "required": ["id"]],
                "annotations": readOnly,
            ],
            [
                "name": "list_pinboards",
                "title": "List pinboards",
                "description": "Pinboards (named collections) with item counts.",
                "inputSchema": ["type": "object", "properties": [String: Any]()],
                "annotations": readOnly,
            ],
        ]
        if writeAllowed {
            tools.append([
                "name": "copy_to_clipboard",
                "title": "Copy text to clipboard",
                "description": "Puts text on the Mac clipboard so the user can paste it. It will also appear in the clipboard history.",
                "inputSchema": ["type": "object",
                                "properties": ["text": ["type": "string", "description": "Text to copy."]],
                                "required": ["text"]],
                "annotations": ["readOnlyHint": false, "destructiveHint": false, "openWorldHint": false],
            ])
        }
        return tools
    }

    private static func callTool(_ name: String, _ args: [String: Any], client: String?) -> [String: Any] {
        guard enabled else {
            return textResult("MCP access is turned off. The user can enable it in Clipnest → Settings → MCP.", isError: true)
        }
        defaults.set(Date(), forKey: "mcpLastAccess")
        defaults.set(client.map { "\(name) (\($0))" } ?? name, forKey: "mcpLastTool")

        if name == "copy_to_clipboard" {
            guard writeAllowed else { return textResult("Writing to the clipboard is not allowed in Clipnest settings.", isError: true) }
            guard let text = args["text"] as? String, !text.isEmpty else { return textResult("`text` is required.", isError: true) }
            let write = {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(text, forType: .string)
            }
            if Thread.isMainThread { write() } else { DispatchQueue.main.sync(execute: write) }
            return textResult("Copied \(text.count) characters to the clipboard.")
        }

        guard let db = database() else {
            return textResult("Clipnest history database not found. Launch Clipnest first.", isError: true)
        }
        let limit = min(max((args["limit"] as? Int) ?? 20, 1), 100)
        let kind = (args["kind"] as? String).flatMap { kinds.contains($0) ? $0 : nil }

        switch name {
        case "search_clipboard":
            guard let q = (args["query"] as? String)?.trimmingCharacters(in: .whitespaces), !q.isEmpty else {
                return textResult("`query` is required.", isError: true)
            }
            return textResult(format(fetch(db, query: q, kind: kind, limit: limit), empty: "No items match “\(q)”."))

        case "list_recent":
            var boardID: String?
            if let board = args["pinboard"] as? String, !board.isEmpty {
                boardID = db.scalarString("SELECT id FROM pinboards WHERE lower(name) = lower(?)", [board])
                if boardID == nil { return textResult("Pinboard “\(board)” not found. Use list_pinboards.", isError: true) }
            }
            let rows = fetch(db, kind: kind, pinboardID: boardID, pinnedOnly: args["pinned_only"] as? Bool ?? false, limit: limit)
            return textResult(format(rows, empty: "No items."))

        case "get_item":
            guard let id = args["id"] as? String, let row = fetch(db, id: id, limit: 1).first else {
                return textResult("Item not found.", isError: true)
            }
            return itemResult(db, row)

        case "list_pinboards":
            var lines: [String] = []
            try? db.query("""
                SELECT p.name, (SELECT count(*) FROM item_pinboards ip WHERE ip.pinboard_id = p.id)
                FROM pinboards p ORDER BY p.sort_order
                """) { r in lines.append("- \(r.string(0) ?? "") (\(r.int(1)) items)") }
            return textResult(lines.isEmpty ? "No pinboards." : lines.joined(separator: "\n"))

        default:
            return textResult("Unknown tool: \(name)", isError: true)
        }
    }

    // MARK: Data

    private struct Row {
        var id: String
        var kind: String
        var date: Date
        var text: String?
        var filePaths: [String]
        var source: String?
        var pinned: Bool
        var boards: String?
    }

    private static func fetch(_ db: SQLite, id: String? = nil, query: String? = nil, kind: String? = nil,
                              pinboardID: String? = nil, pinnedOnly: Bool = false, limit: Int) -> [Row] {
        var cond: [String] = []
        var args: [Any?] = []
        if let id { cond.append("i.id = ?"); args.append(id) }
        if let kind { cond.append("i.kind = ?"); args.append(kind) }
        if pinnedOnly { cond.append("i.pinned_at IS NOT NULL") }
        if let pinboardID {
            cond.append("EXISTS (SELECT 1 FROM item_pinboards p WHERE p.item_id = i.id AND p.pinboard_id = ?)")
            args.append(pinboardID)
        }
        if let q = query {
            if q.unicodeScalars.count >= 3 {
                cond.append("i.seq IN (SELECT rowid FROM items_fts WHERE items_fts MATCH ?)")
                args.append("\"" + q.replacingOccurrences(of: "\"", with: "\"\"") + "\"")
            } else {
                cond.append("(ci_contains(i.text, ?) OR ci_contains(i.source_name, ?) OR ci_contains(i.file_names, ?))")
                args += [q, q, q]
            }
        }
        var sql = """
        SELECT i.id, i.kind, i.date, i.text, i.file_paths, i.source_name, i.pinned_at IS NOT NULL,
               (SELECT group_concat(b.name, ', ') FROM item_pinboards p JOIN pinboards b ON b.id = p.pinboard_id
                WHERE p.item_id = i.id)
        FROM items i
        """
        if !cond.isEmpty { sql += " WHERE " + cond.joined(separator: " AND ") }
        sql += " ORDER BY i.pinned_at IS NULL, i.pinned_at DESC, i.date DESC LIMIT ?"
        args.append(limit)

        var rows: [Row] = []
        try? db.query(sql, args) { r in
            let paths = r.string(4).flatMap { try? JSONDecoder().decode([String].self, from: Data($0.utf8)) } ?? []
            rows.append(Row(id: r.string(0) ?? "", kind: r.string(1) ?? "", date: Date(timeIntervalSince1970: r.double(2)),
                            text: r.string(3), filePaths: paths, source: r.string(5), pinned: r.int(6) == 1,
                            boards: r.string(7)))
        }
        return rows
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    private static func header(_ r: Row) -> String {
        var parts = ["id: \(r.id)", r.kind, dateFormatter.string(from: r.date)]
        if let s = r.source { parts.append("from \(s)") }
        if r.pinned { parts.append("pinned") }
        if let b = r.boards { parts.append("pinboards: \(b)") }
        return parts.joined(separator: " | ")
    }

    private static func preview(_ r: Row) -> String {
        switch r.kind {
        case "file": return r.filePaths.joined(separator: "\n")
        case "image": return "(image — use get_item to view)"
        default:
            let t = (r.text ?? "").replacingOccurrences(of: "\n", with: " ⏎ ")
            return t.count > 300 ? String(t.prefix(300)) + "… (\(r.text?.count ?? 0) chars, use get_item)" : t
        }
    }

    private static func format(_ rows: [Row], empty: String) -> String {
        guard !rows.isEmpty else { return empty }
        return rows.map { "[\(header($0))]\n\(preview($0))" }.joined(separator: "\n\n")
    }

    private static func itemResult(_ db: SQLite, _ r: Row) -> [String: Any] {
        var content: [[String: Any]] = []
        switch r.kind {
        case "file":
            content.append(["type": "text", "text": "[\(header(r))]\n" + r.filePaths.joined(separator: "\n")])
        case "image":
            content.append(["type": "text", "text": "[\(header(r))]"])
            if let png = imagePNG(db, itemID: r.id) {
                content.append(["type": "image", "data": png.base64EncodedString(), "mimeType": "image/png"])
            } else {
                content.append(["type": "text", "text": "(image data unavailable or larger than 5 MB)"])
            }
        default:
            var text = r.text ?? ""
            if text.count > 200_000 { text = String(text.prefix(200_000)) + "\n… (truncated)" }
            content.append(["type": "text", "text": "[\(header(r))]\n\(text)"])
        }
        return ["content": content, "isError": false]
    }

    private static func imagePNG(_ db: SQLite, itemID: String) -> Data? {
        var files: [(type: String, file: String)] = []
        try? db.query("SELECT type, file FROM representations WHERE item_id = ? ORDER BY item_index, rep_index", [itemID]) { r in
            files.append((r.string(0) ?? "", r.string(1) ?? ""))
        }
        let blobDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Clipnest/blobs")
        for preferred in ["public.png", "public.tiff", "public.jpeg", "public.heic"] {
            guard let f = files.first(where: { $0.type == preferred }),
                  let data = try? Data(contentsOf: blobDir.appendingPathComponent(f.file)) else { continue }
            let png = preferred == "public.png" ? data
                : NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:])
            if let png, png.count <= 5 * 1024 * 1024 { return png }
        }
        return nil
    }

    private static func textResult(_ text: String, isError: Bool = false) -> [String: Any] {
        ["content": [["type": "text", "text": text]], "isError": isError]
    }
}
