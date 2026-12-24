import AppKit
import ApplicationServices
import Carbon

/// Writes items to the pasteboard and pastes them into the front app.
@MainActor
enum Paster {
    static func write(_ item: ClipItem, plain: Bool) {
        let pb = NSPasteboard.general
        pb.clearContents()
        if plain {
            pb.setString(item.plainText ?? "", forType: .string)
        } else {
            var objects: [NSPasteboardItem] = []
            for reps in Store.shared.representations(for: item.id) {
                let pi = NSPasteboardItem()
                for r in reps {
                    if let d = Store.shared.data(for: r) { pi.setData(d, forType: .init(r.type)) }
                }
                objects.append(pi)
            }
            if objects.isEmpty, let t = item.plainText { pb.setString(t, forType: .string) } else { pb.writeObjects(objects) }
        }
        ClipboardMonitor.shared.markOwnChange(pb.changeCount)
    }

    /// Simulates ⌘V in the frontmost app. Needs Accessibility permission.
    static func sendCmdV() {
        let src = CGEventSource(stateID: .combinedSessionState)
        let v = CGKeyCode(kVK_ANSI_V)
        let down = CGEvent(keyboardEventSource: src, virtualKey: v, keyDown: true)
        let up = CGEvent(keyboardEventSource: src, virtualKey: v, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }

    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func requestTrust() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
