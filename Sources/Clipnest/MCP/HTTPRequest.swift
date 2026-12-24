import Foundation

/// A minimal parsed HTTP/1.1 request.
struct HTTPRequest {
    var method: String
    var path: String
    var headers: [String: String]
    var body: Data

    static func parse(_ buf: Data) -> HTTPRequest? {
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
        return HTTPRequest(method: String(requestLine[0]), path: String(requestLine[1]), headers: headers,
                       body: Data(body.prefix(length)))
    }

    /// False for requests from web pages (Origin) and DNS rebinding (Host).
    var isFromThisMac: Bool {
        if let origin = headers["origin"], !Self.isLoopback(url: origin) { return false }
        if let host = headers["host"], !Self.isLoopback(url: "http://" + host) { return false }
        return true
    }

    /// Compares the whole host name: `localhost.example.com` is not local.
    private static func isLoopback(url: String) -> Bool {
        guard let c = URLComponents(string: url), c.scheme == "http", c.user == nil, let host = c.host else { return false }
        return ["127.0.0.1", "localhost", "[::1]", "::1"].contains(host.lowercased())
    }
}
