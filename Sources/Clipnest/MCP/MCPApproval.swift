import AppKit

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
