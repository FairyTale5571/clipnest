import AppKit
import ServiceManagement

/// Launch at login. macOS owns the state, so it is always read back from the system.
@MainActor
final class LaunchAtLogin: ObservableObject {
    static let shared = LaunchAtLogin()
    private static let askedKey = "didAskLaunchAtLogin"

    @Published private(set) var status = SMAppService.mainApp.status
    @Published private(set) var error: String?

    var isOn: Bool { status == .enabled || status == .requiresApproval }
    /// Registered, but switched off by the user in System Settings → Login Items.
    var needsApproval: Bool { status == .requiresApproval }

    func refresh() { status = SMAppService.mainApp.status }

    func set(_ on: Bool) {
        error = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Clipnest: launch at login failed: \(error)")
            refresh()
            // Registering an item the user has switched off throws, but only needs their approval.
            if !(on && needsApproval) { self.error = L("Не удалось изменить автозапуск: %@", error.localizedDescription) }
        }
        refresh()
    }

    func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }

    /// Asks once, and only for an installed copy: a login item must not point into a disk image.
    func askOnFirstLaunch() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Self.askedKey), Self.isInstalled(Bundle.main.bundleURL) else { return }
        defaults.set(true, forKey: Self.askedKey)
        refresh()
        guard !isOn else { return }

        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("Запускать Clipnest при входе в систему?")
        alert.informativeText = L("Тогда история буфера будет собираться сразу после включения Mac. Это можно изменить в настройках Clipnest.")
        alert.addButton(withTitle: L("Запускать"))
        alert.addButton(withTitle: L("Не сейчас"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        set(true)
        if needsApproval { openSystemSettings() }
        if let error {
            let failure = NSAlert()
            failure.messageText = error
            failure.runModal()
        }
    }

    nonisolated static func isInstalled(_ app: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        let path = app.standardizedFileURL.path
        return path.hasPrefix("/Applications/") || path.hasPrefix(home.appendingPathComponent("Applications").path + "/")
    }
}
