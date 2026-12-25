import AppKit

/// Keeps the installed app up to date: on a timer if allowed in settings, or from the menu.
@MainActor
final class Updater {
    static let shared = Updater()
    static let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"

    private let app = Bundle.main.bundleURL
    private var timer: Timer?
    private var busy = false

    func start() {
        guard LaunchAtLogin.isInstalled(app) else { return } // not for development builds or a disk image
        let t = Timer(timeInterval: 6 * 3600, repeats: true) { _ in
            MainActor.assumeIsolated { Updater.shared.checkInBackground() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        checkInBackground()
    }

    func checkInBackground() {
        guard AppSettings.shared.autoUpdate, !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let release = try await AppUpdate.latest()
                guard AppUpdate.isNewer(release.version, than: Self.currentVersion) else { return }
                let staged = try await prepare(release)
                // Restart only when nobody is looking at Clipnest.
                while !isIdle { try await Task.sleep(for: .seconds(20)) }
                try installAndRelaunch(staged)
            } catch {
                NSLog("Clipnest: update failed: \(error)")
            }
        }
    }

    func checkManually() {
        guard LaunchAtLogin.isInstalled(app) else {
            show(L("Перенесите Clipnest в папку «Программы», чтобы он мог обновляться."))
            return
        }
        guard !busy else {
            show(L("Обновление уже загружается."))
            return
        }
        busy = true
        Task {
            defer { busy = false }
            do {
                let release = try await AppUpdate.latest()
                guard AppUpdate.isNewer(release.version, than: Self.currentVersion) else {
                    show(L("У вас последняя версия Clipnest: %@.", Self.currentVersion))
                    return
                }
                guard show(L("Доступен Clipnest %@", release.version),
                           L("Сейчас установлена версия %@. Clipnest загрузит обновление и перезапустится.", Self.currentVersion),
                           buttons: [L("Обновить"), L("Не сейчас")]) == .alertFirstButtonReturn else { return }
                try installAndRelaunch(try await prepare(release))
            } catch {
                NSLog("Clipnest: update failed: \(error)")
                if show(L("Не удалось обновить Clipnest"), L("Новую версию можно скачать со страницы релизов."),
                        buttons: [L("Открыть страницу"), L("Отмена")]) == .alertFirstButtonReturn {
                    NSWorkspace.shared.open(AppUpdate.releasesPage)
                }
            }
        }
    }

    private var isIdle: Bool {
        !PanelController.shared.isVisible && !AppDelegate.shared.isSettingsVisible && NSApp.modalWindow == nil
    }

    private func prepare(_ release: AppUpdate.Release) async throws -> URL {
        let app = app
        return try await Task.detached { try await AppUpdate.prepare(release, toReplace: app, current: Updater.currentVersion) }.value
    }

    private func installAndRelaunch(_ staged: URL) throws {
        try AppUpdate.install(staged, over: app)
        // A helper opens the new copy as soon as this process is gone.
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = ["-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open \"$2\"",
                            "sh", String(ProcessInfo.processInfo.processIdentifier), app.path]
        try helper.run()
        NSApp.terminate(nil)
    }

    @discardableResult
    private func show(_ title: String, _ text: String = "", buttons: [String] = []) -> NSApplication.ModalResponse {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        for button in buttons { alert.addButton(withTitle: button) }
        return alert.runModal()
    }
}
