import AppKit
import SwiftUI

struct CardMenu: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: PanelState
    let item: ClipItem

    var body: some View {
        Button(L("Вставить")) { PanelController.shared.paste(item) }
        Button(L("Вставить как простой текст")) { PanelController.shared.paste(item, plain: true) }
        Button(L("Скопировать")) { PanelController.shared.copy(item) }
        Divider()
        Button(item.isPinnedToTop ? L("Открепить") : L("Закрепить наверху")) { store.togglePinToTop(item.id) }
        Menu(L("Пинборды")) {
            ForEach(store.pinboards) { pb in
                Button {
                    store.togglePin(item.id, board: pb.id)
                } label: {
                    if item.pinboards.contains(pb.id) { Label(pb.name, systemImage: "checkmark") } else { Text(pb.name) }
                }
            }
            if !store.pinboards.isEmpty { Divider() }
            Button(L("Новый пинборд…")) {
                let pb = store.addPinboard()
                store.togglePin(item.id, board: pb.id)
                state.editingPinboard = pb.id
            }
        }
        if item.kind == .link, let t = item.text, let url = URL(string: t.trimmingCharacters(in: .whitespacesAndNewlines)) {
            Button(L("Открыть ссылку")) { PanelController.shared.hide(); NSWorkspace.shared.open(url) }
        }
        if item.kind == .file, let paths = item.filePaths {
            Button(L("Показать в Finder")) {
                PanelController.shared.hide()
                NSWorkspace.shared.activateFileViewerSelecting(paths.map { URL(fileURLWithPath: $0) })
            }
        }
        Button(L("Просмотр")) {
            if let i = store.results.firstIndex(where: { $0.id == item.id }) { state.selection = i }
            PanelController.shared.togglePreview()
        }
        Divider()
        Button(L("Удалить"), role: .destructive) { PanelController.shared.delete(item) }
    }
}
