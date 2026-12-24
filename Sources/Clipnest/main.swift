import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static var shared: AppDelegate!

    private var statusItem: NSStatusItem!
    private var hotKey: HotKey?
    private var settingsWindow: NSWindow?
    private var retentionTimer: Timer?
    private var pauseItem: NSMenuItem!
    private var openItem: NSMenuItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        _ = Store.shared
        PanelController.shared.setup()
        ClipboardMonitor.shared.start()
        setupStatusItem()
        registerHotKey()

        let settings = AppSettings.shared
        settings.onHotKeyChange = { [weak self] in self?.registerHotKey() }
        settings.onRetentionChange = { Store.shared.applyRetention() }
        settings.onMCPChange = { MCPHTTPServer.shared.apply() }
        MCPHTTPServer.shared.apply()
        settings.onCaptureChange = { ScreenCaptureWatcher.shared.apply() }
        ScreenCaptureWatcher.shared.apply()

        let t = Timer(timeInterval: 3600, repeats: true) { _ in
            MainActor.assumeIsolated { Store.shared.applyRetention() }
        }
        RunLoop.main.add(t, forMode: .common)
        retentionTimer = t

        // Debug: `Clipnest --snapshot out.png` renders the panel to a PNG and quits.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot-settings"), args.indices.contains(i + 1) {
            openSettings()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                if let view = self.settingsWindow?.contentView,
                   let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: args[i + 1]))
                }
                NSApp.terminate(nil)
            }
            return
        }
        if let i = args.firstIndex(of: "--snapshot"), args.indices.contains(i + 1) {
            PanelController.shared.show()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                PanelController.shared.snapshot(to: URL(fileURLWithPath: args[i + 1]))
                NSApp.terminate(nil)
            }
            return
        }

        if !UserDefaults.standard.bool(forKey: "didOnboard") {
            UserDefaults.standard.set(true, forKey: "didOnboard")
            if settings.pasteDirectly && !Paster.isTrusted { Paster.requestTrust() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        Store.shared.saveNow()
    }

    private func registerHotKey() {
        hotKey?.unregister()
        let p = AppSettings.shared.hotKey
        hotKey = HotKey(keyCode: p.keyCode, modifiers: p.modifiers) {
            MainActor.assumeIsolated { PanelController.shared.toggle() }
        }
        openItem?.title = "Открыть Clipnest (\(p.title))"
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let img = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: "Clipnest")
        img?.isTemplate = true
        statusItem.button?.image = img

        let menu = NSMenu()
        menu.delegate = self
        openItem = NSMenuItem(title: "Открыть Clipnest", action: #selector(openPanel), keyEquivalent: "")
        pauseItem = NSMenuItem(title: "Приостановить сбор", action: #selector(togglePause), keyEquivalent: "")
        menu.addItem(openItem)
        menu.addItem(pauseItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Настройки…", action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(NSMenuItem(title: "Очистить историю…", action: #selector(clearHistory), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Выйти", action: #selector(quit), keyEquivalent: "q"))
        for item in menu.items { item.target = self }
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        pauseItem.title = AppSettings.shared.paused ? "Возобновить сбор" : "Приостановить сбор"
        openItem.title = "Открыть Clipnest (\(AppSettings.shared.hotKey.title))"
    }

    @objc private func openPanel() {
        // Let the status menu close first so the panel can become key.
        DispatchQueue.main.async { PanelController.shared.show() }
    }

    @objc private func togglePause() { AppSettings.shared.paused.toggle() }

    @objc func openSettings() {
        PanelController.shared.hide()
        if settingsWindow == nil {
            let host = NSHostingController(rootView: SettingsView()
                .environmentObject(AppSettings.shared)
                .environmentObject(Store.shared))
            let w = NSWindow(contentViewController: host)
            w.title = "Настройки Clipnest"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            settingsWindow = w
        }
        settingsWindow?.center()
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func clearHistory() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Очистить историю?"
        alert.informativeText = "Будут удалены все записи, кроме закреплённых и сохранённых в пинбордах. Это нельзя отменить."
        alert.addButton(withTitle: "Очистить")
        alert.addButton(withTitle: "Отмена")
        alert.buttons.first?.hasDestructiveAction = true
        if alert.runModal() == .alertFirstButtonReturn { Store.shared.clearHistory() }
    }

    @objc private func quit() { NSApp.terminate(nil) }
}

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
