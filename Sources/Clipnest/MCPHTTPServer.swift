import AppKit
import Network

/// Live status of the local MCP endpoint, for the Settings UI.
@MainActor
final class MCPStatus: ObservableObject {
    static let shared = MCPStatus()
    @Published var running = false
    @Published var error: String?
}

/// MCP "Streamable HTTP" endpoint on http://127.0.0.1:<port>/mcp.
/// Listens on loopback only, and only while MCP is enabled. New clients must be approved by the user.
final class MCPHTTPServer: @unchecked Sendable {
    static let shared = MCPHTTPServer()

    private let queue = DispatchQueue(label: "local.clipnest.mcp-http")
    private var listener: NWListener?
    private var sessions: [String: String] = [:] // session id → client name (queue only)
    private var denied = Set<String>()            // clients refused since the server started

    @MainActor
    func apply() {
        let s = AppSettings.shared
        let enabled = s.mcpEnabled
        let port = UInt16(clamping: s.mcpPort)
        queue.async { enabled ? self.start(port) : self.stop() }
    }

    func revoke(_ client: String) {
        queue.async { self.sessions = self.sessions.filter { $0.value != client } }
    }

    // MARK: Listener

    private func setStatus(running: Bool, error: String?) {
        DispatchQueue.main.async {
            MCPStatus.shared.running = running
            MCPStatus.shared.error = error
        }
    }

    private func start(_ port: UInt16) {
        stop()
        guard let p = NWEndpoint.Port(rawValue: port), port > 0 else {
            setStatus(running: false, error: "Неверный порт")
            return
        }
        let params = NWParameters.tcp
        params.requiredInterfaceType = .loopback
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: p)
        params.allowLocalEndpointReuse = true
        do {
            let l = try NWListener(using: params)
            l.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    self?.setStatus(running: true, error: nil)
                case .failed(let e):
                    self?.setStatus(running: false, error: "Порт \(port) занят или недоступен (\(e.localizedDescription))")
                    self?.listener?.cancel()
                    self?.listener = nil
                default:
                    break
                }
            }
            l.newConnectionHandler = { [weak self] conn in
                conn.start(queue: self!.queue)
                self?.receive(conn, buffer: Data())
            }
            l.start(queue: queue)
            listener = l
        } catch {
            setStatus(running: false, error: error.localizedDescription)
        }
    }

    private func stop() {
        listener?.cancel()
        listener = nil
        sessions.removeAll()
        denied.removeAll()
        setStatus(running: false, error: nil)
    }

    // MARK: HTTP

    private struct Request {
        var method: String
        var path: String
        var headers: [String: String]
        var body: Data

        static func parse(_ buf: Data) -> Request? {
            guard let headerEnd = buf.range(of: Data("\r\n\r\n".utf8)),
                  let head = String(data: buf[buf.startIndex..<headerEnd.lowerBound], encoding: .utf8) else { return nil }
            var lines = head.components(separatedBy: "\r\n")
            let requestLine = lines.removeFirst().split(separator: " ")
            guard requestLine.count >= 2 else { return nil }
            var headers: [String: String] = [:]
            for line in lines {
                guard let colon = line.firstIndex(of: ":") else { continue }
                headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
            let length = Int(headers["content-length"] ?? "0") ?? 0
            let body = buf[headerEnd.upperBound...]
            guard body.count >= length else { return nil }
            return Request(method: String(requestLine[0]), path: String(requestLine[1]), headers: headers,
                           body: Data(body.prefix(length)))
        }
    }

    private func receive(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, error in
            guard let self else { return }
            var buf = buffer
            if let data { buf.append(data) }
            if buf.count > 10 << 20 {
                self.respond(conn, 413)
            } else if let req = Request.parse(buf) {
                self.route(req, conn)
            } else if done || error != nil {
                conn.cancel()
            } else {
                self.receive(conn, buffer: buf)
            }
        }
    }

    private static func isLocal(_ value: String) -> Bool {
        let v = value.replacingOccurrences(of: "http://", with: "")
        return v.hasPrefix("127.0.0.1") || v.hasPrefix("localhost") || v.hasPrefix("[::1]")
    }

    private func route(_ r: Request, _ conn: NWConnection) {
        // Block web pages (Origin) and DNS-rebinding (Host) from talking to the endpoint.
        if let origin = r.headers["origin"], !Self.isLocal(origin) { return respond(conn, 403) }
        if let host = r.headers["host"], !Self.isLocal(host) { return respond(conn, 403) }
        guard r.path.split(separator: "?").first == "/mcp" else { return respond(conn, 404) }

        switch r.method {
        case "POST":
            handlePost(r, conn)
        case "DELETE":
            if let sid = r.headers["mcp-session-id"] { sessions[sid] = nil }
            respond(conn, 200)
        case "GET":
            respond(conn, 405, headers: ["Allow": "POST, DELETE"]) // no server-initiated stream
        default:
            respond(conn, 405, headers: ["Allow": "POST, DELETE"])
        }
    }

    private func handlePost(_ r: Request, _ conn: NWConnection) {
        guard let msg = try? JSONSerialization.jsonObject(with: r.body) as? [String: Any] else {
            return respondJSON(conn, 400, MCPServer.errorResponse(id: nil, code: -32700, message: "Parse error"))
        }

        if (msg["method"] as? String) == "initialize" {
            let client = MCPServer.clientName(msg)
            let finish: @Sendable (Bool) -> Void = { [weak self] allowed in
                guard let self else { return }
                guard allowed else {
                    return self.respondJSON(conn, 403, MCPServer.errorResponse(
                        id: msg["id"], code: -32001, message: "Access to Clipnest was denied by the user."))
                }
                MCPServer.recordClient(client)
                let sid = UUID().uuidString
                self.sessions[sid] = client
                self.respondJSON(conn, 200, MCPServer.process(msg, client: client), headers: ["Mcp-Session-Id": sid])
            }
            if MCPServer.isApproved(client) {
                finish(true)
            } else if denied.contains(client) {
                finish(false)
            } else {
                DispatchQueue.main.async {
                    let allowed = MainActor.assumeIsolated { MCPApproval.ask(client: client) }
                    self.queue.async {
                        if !allowed { self.denied.insert(client) }
                        finish(allowed)
                    }
                }
            }
            return
        }

        guard let sid = r.headers["mcp-session-id"] else {
            return respondJSON(conn, 400, MCPServer.errorResponse(id: msg["id"], code: -32600, message: "Missing Mcp-Session-Id header"))
        }
        guard let client = sessions[sid] else { return respond(conn, 404) } // client will re-initialize
        if let response = MCPServer.process(msg, client: client) {
            respondJSON(conn, 200, response)
        } else {
            respond(conn, 202)
        }
    }

    private func respondJSON(_ conn: NWConnection, _ code: Int, _ obj: [String: Any]?, headers: [String: String] = [:]) {
        let body = obj.flatMap { try? JSONSerialization.data(withJSONObject: $0, options: [.withoutEscapingSlashes]) } ?? Data()
        respond(conn, code, body: body, headers: headers.merging(["Content-Type": "application/json"]) { a, _ in a })
    }

    private func respond(_ conn: NWConnection, _ code: Int, body: Data = Data(), headers: [String: String] = [:]) {
        let reasons = [200: "OK", 202: "Accepted", 400: "Bad Request", 403: "Forbidden", 404: "Not Found",
                       405: "Method Not Allowed", 413: "Payload Too Large"]
        var head = "HTTP/1.1 \(code) \(reasons[code] ?? "Error")\r\n"
        for (k, v) in headers { head += "\(k): \(v)\r\n" }
        head += "Content-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        conn.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in conn.cancel() })
    }
}

/// Asks the user whether a new AI app may read the clipboard history.
@MainActor
enum MCPApproval {
    static func ask(client: String) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Разрешить «\(client)» доступ к Clipnest?"
        alert.informativeText = "Приложение сможет искать и читать историю буфера обмена. Прочитанное может быть отправлено в облачную ИИ-модель."
        alert.addButton(withTitle: "Разрешить")
        alert.addButton(withTitle: "Отклонить")
        alert.icon = NSImage(systemSymbolName: "lock.shield", accessibilityDescription: nil)
        return alert.runModal() == .alertFirstButtonReturn
    }
}
