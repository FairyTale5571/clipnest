import AppKit
import Foundation

/// Puts new macOS screenshots and screen recordings on the clipboard as soon as they are saved.
/// Watches the folder where macOS saves captures and recognizes them by the extended attributes
/// the system sets, so other files in that folder are ignored.
@MainActor
final class ScreenCaptureWatcher: ObservableObject {
    static let shared = ScreenCaptureWatcher()

    @Published private(set) var error: String?
    @Published private(set) var folder: URL?

    private enum Kind { case screenshot, recording }

    private var source: DispatchSourceFileSystemObject?
    private var folderTimer: Timer?
    private var known = Set<String>()

    private static let maxImageBytes = 100 * 1024 * 1024

    /// Starts, stops or re-targets the watcher to match the settings.
    func apply() {
        let s = AppSettings.shared
        guard s.copyScreenshots || s.copyRecordings else { return stop() }
        let target = Self.captureFolder()
        if source == nil || folder != target { watch(target) }
        if folderTimer == nil {
            // The user can change the save location (⇧⌘5 → Options) or grant folder access at any time.
            let t = Timer(timeInterval: 5, repeats: true) { _ in
                MainActor.assumeIsolated { ScreenCaptureWatcher.shared.apply() }
            }
            RunLoop.main.add(t, forMode: .common)
            folderTimer = t
        }
    }

    private func stop() {
        source?.cancel()
        source = nil
        folderTimer?.invalidate()
        folderTimer = nil
        folder = nil
        error = nil
    }

    /// Where macOS saves captures; the Desktop unless changed.
    private static func captureFolder() -> URL {
        if let override = UserDefaults.standard.string(forKey: "screenCaptureFolder") { // for tests
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        let app = "com.apple.screencapture" as CFString
        CFPreferencesAppSynchronize(app)
        if let path = CFPreferencesCopyAppValue("location" as CFString, app) as? String, !path.isEmpty {
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
    }

    private func watch(_ url: URL) {
        source?.cancel()
        source = nil
        folder = url

        // Listing the folder is also what makes macOS ask for access to it.
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: url.path) else {
            error = L("Нет доступа к папке «%@». Разрешите его: Конфиденциальность и безопасность → Файлы и папки → Clipnest.", url.lastPathComponent)
            return
        }
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else {
            error = L("Не удалось следить за папкой «%@».", url.lastPathComponent)
            return
        }
        error = nil
        known = Set(names) // only captures made from now on

        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .delete, .rename], queue: .main)
        src.setEventHandler { [weak self, weak src] in
            MainActor.assumeIsolated {
                guard let self, let src else { return }
                if !src.data.isDisjoint(with: [.delete, .rename]) {
                    // The folder itself was moved or removed; the timer picks up the new one.
                    self.source?.cancel()
                    self.source = nil
                } else {
                    self.scan()
                }
            }
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        source = src
    }

    private func scan() {
        guard let folder, let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        let current = Set(names)
        let new = current.subtracting(known)
        known = current
        for name in new where !name.hasPrefix(".") { // macOS writes to a hidden temp file first
            inspect(folder.appendingPathComponent(name), attempt: 0, lastSize: -1)
        }
    }

    /// Waits until the file is marked as a capture and has stopped growing, then copies it.
    private func inspect(_ url: URL, attempt: Int, lastSize: Int) {
        guard attempt < 20, let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else { return }
        let size = (attrs[.size] as? Int) ?? 0
        if size > 0, size == lastSize, let kind = Self.kind(of: url) {
            copy(url, kind: kind)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            self.inspect(url, attempt: attempt + 1, lastSize: size)
        }
    }

    private static func kind(of url: URL) -> Kind? {
        if hasFlag("kMDItemIsScreenCapture", url) { return .screenshot }
        if hasFlag("kMDItemIsScreenRecording", url) { return .recording }
        return nil
    }

    private static func hasFlag(_ name: String, _ url: URL) -> Bool {
        let attr = "com.apple.metadata:" + name
        var buf = [UInt8](repeating: 0, count: 1024)
        let n = getxattr(url.path, attr, &buf, buf.count, 0, 0)
        guard n > 0 else { return false }
        return (try? PropertyListSerialization.propertyList(from: Data(buf[0..<n]), format: nil)) as? Bool ?? false
    }

    private func copy(_ url: URL, kind: Kind) {
        let s = AppSettings.shared
        let pb = NSPasteboard.general

        switch kind {
        case .screenshot:
            guard s.copyScreenshots, let png = Self.pngData(url), png.count <= Self.maxImageBytes else { return }
            // The picture itself: it can be pasted anywhere and survives deletion of the file.
            pb.clearContents()
            pb.setData(png, forType: .png)
        case .recording:
            guard s.copyRecordings else { return }
            // Apps accept video from the clipboard only as a file.
            pb.clearContents()
            pb.writeObjects([url as NSURL])
        }
        ClipboardMonitor.shared.attributeChange(pb.changeCount, bundleID: "com.apple.screenshot.launcher",
                                                name: kind == .screenshot ? L("Снимок экрана") : L("Запись экрана"))
    }

    private static func pngData(_ url: URL) -> Data? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        if url.pathExtension.lowercased() == "png" { return data }
        return NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:])
    }
}
