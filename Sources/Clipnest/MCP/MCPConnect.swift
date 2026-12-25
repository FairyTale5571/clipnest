import AppKit
import Foundation

/// One-click setup of Clipnest's MCP server in popular AI tools.
@MainActor
enum MCPConnect {
    enum Tool: String, CaseIterable, Identifiable {
        case claudeCode, claudeDesktop, cursor, vscode
        var id: String { rawValue }
        var title: String {
            switch self {
            case .claudeCode: "Claude Code"
            case .claudeDesktop: "Claude Desktop"
            case .cursor: "Cursor"
            case .vscode: "VS Code"
            }
        }
    }

    static var url: String { "http://127.0.0.1:\(AppSettings.shared.mcpPort)/mcp" }
    static var executable: String { Bundle.main.executablePath ?? "/Applications/Clipnest.app/Contents/MacOS/Clipnest" }
    static var isInApplications: Bool { Bundle.main.bundlePath.hasPrefix("/Applications/") }

    private static let home = FileManager.default.homeDirectoryForCurrentUser

    /// Returns a message for the user.
    static func connect(_ tool: Tool) -> String {
        switch tool {
        case .claudeCode: return connectClaudeCode()
        case .claudeDesktop:
            // Claude Desktop starts local servers as processes, so it uses the stdio mode of this same app.
            return patchJSON(
                at: home.appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json"),
                container: "mcpServers", entry: ["command": executable, "args": ["--mcp"]],
                requireDir: true, done: L("Готово. Перезапустите Claude Desktop, чтобы он увидел Clipnest."),
                missing: L("Claude Desktop не найден."))
        case .cursor:
            return patchJSON(
                at: home.appendingPathComponent(".cursor/mcp.json"),
                container: "mcpServers", entry: ["url": url],
                requireDir: false, done: L("Готово. Clipnest добавлен в Cursor (Settings → MCP)."),
                missing: "")
        case .vscode:
            return patchJSON(
                at: home.appendingPathComponent("Library/Application Support/Code/User/mcp.json"),
                container: "servers", entry: ["type": "http", "url": url],
                requireDir: true, done: L("Готово. Clipnest добавлен в VS Code (MCP: List Servers)."),
                missing: L("VS Code не найден."))
        }
    }

    static func copyJSONConfig() {
        let json = """
        {
          "mcpServers": {
            "clipnest": { "url": "\(url)" }
          }
        }
        """
        copy(json)
    }

    static func copy(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        ClipboardMonitor.shared.markOwnChange(pb.changeCount)
    }

    // MARK: Claude Code (via its own CLI)

    private static func connectClaudeCode() -> String {
        let command = "claude mcp add --transport http --scope user clipnest \(url)"
        let candidates = [
            home.appendingPathComponent(".local/bin/claude").path,
            home.appendingPathComponent(".claude/local/claude").path,
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude",
        ]
        guard let claude = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            copy(command)
            return L("Claude Code не найден автоматически. Команда скопирована — вставьте её в терминал:\n\n%@", command)
        }
        _ = run(claude, ["mcp", "remove", "--scope", "user", "clipnest"]) // replace an old entry, if any
        let (status, output) = run(claude, ["mcp", "add", "--transport", "http", "--scope", "user", "clipnest", url])
        if status == 0 { return L("Готово. Clipnest добавлен в Claude Code для всех проектов.") }
        copy(command)
        return L("Не получилось добавить автоматически. Команда скопирована — вставьте её в терминал.\n\n%@", output)
    }

    private static func run(_ path: String, _ args: [String]) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = [home.appendingPathComponent(".local/bin").path, "/opt/homebrew/bin", "/usr/local/bin",
                       "/usr/bin", "/bin", env["PATH"] ?? ""].joined(separator: ":")
        p.environment = env
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (-1, error.localizedDescription) }
        p.waitUntilExit()
        let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return (p.terminationStatus, out.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // MARK: JSON config files

    /// Adds/replaces `container.clipnest = entry`, keeping everything else. Backs up the original to *.bak.
    private static func patchJSON(at url: URL, container: String, entry: [String: Any],
                                  requireDir: Bool, done: String, missing: String) -> String {
        let fm = FileManager.default
        let dir = url.deletingLastPathComponent()
        if requireDir && !fm.fileExists(atPath: dir.path) { return missing }

        var root: [String: Any] = [:]
        if let data = try? Data(contentsOf: url), !data.isEmpty {
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return L("Не удалось прочитать %@ — файл не является корректным JSON. Ничего не изменено.", url.path)
            }
            root = obj
            try? fm.removeItem(at: url.appendingPathExtension("bak"))
            try? fm.copyItem(at: url, to: url.appendingPathExtension("bak"))
        }
        var servers = root[container] as? [String: Any] ?? [:]
        servers["clipnest"] = entry
        root[container] = servers

        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: root,
                                                  options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            try data.write(to: url, options: .atomic)
        } catch {
            return L("Не удалось записать %@: %@", url.path, error.localizedDescription)
        }
        return done
    }
}
