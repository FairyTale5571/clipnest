import AppKit

/// Asks the user whether a new AI app may read the clipboard history.
@MainActor
enum MCPApproval {
    static func ask(client: String) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("Разрешить «%@» доступ к Clipnest?", client)
        alert.informativeText = L("Приложение сможет искать и читать историю буфера обмена. Прочитанное может быть отправлено в облачную ИИ-модель.")
        alert.addButton(withTitle: L("Разрешить"))
        alert.addButton(withTitle: L("Отклонить"))
        alert.icon = NSImage(systemSymbolName: "lock.shield", accessibilityDescription: nil)
        return alert.runModal() == .alertFirstButtonReturn
    }
}
