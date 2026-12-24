import AppKit

// `Clipnest --mcp`: run as an MCP server over stdio instead of the menu bar app.
if CommandLine.arguments.contains("--mcp") {
    MCPServer.run()
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
