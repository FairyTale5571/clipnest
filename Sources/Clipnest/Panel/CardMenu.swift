import AppKit
import SwiftUI

struct CardMenu: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var state: PanelState
    let item: ClipItem

    var body: some View {
        Button("Вставить") { PanelController.shared.paste(item) }
        Button("Вставить как простой текст") { PanelController.shared.paste(item, plain: true) }
        Button("Скопировать") { PanelController.shared.copy(item) }
        Divider()
        Button(item.isPinnedToTop ? "Открепить" : "Закрепить наверху") { store.togglePinToTop(item.id) }
        Menu("Пинборды") {
            ForEach(store.pinboards) { pb in
                Button {
                    store.togglePin(item.id, board: pb.id)
                } label: {
                    if item.pinboards.contains(pb.id) { Label(pb.name, systemImage: "checkmark") } else { Text(pb.name) }
                }
            }
            if !store.pinboards.isEmpty { Divider() }
            Button("Новый пинборд…") {
                let pb = store.addPinboard()
                store.togglePin(item.id, board: pb.id)
                state.editingPinboard = pb.id
            }
        }
        if item.kind == .link, let t = item.text, let url = URL(string: t.trimmingCharacters(in: .whitespacesAndNewlines)) {
            Button("Открыть ссылку") { PanelController.shared.hide(); NSWorkspace.shared.open(url) }
        }
        if item.kind == .file, let paths = item.filePaths {
            Button("Показать в Finder") {
                PanelController.shared.hide()
                NSWorkspace.shared.activateFileViewerSelecting(paths.map { URL(fileURLWithPath: $0) })
            }
        }
        Button("Просмотр") {
            if let i = store.results.firstIndex(where: { $0.id == item.id }) { state.selection = i }
            PanelController.shared.togglePreview()
        }
        Divider()
        Button("Удалить", role: .destructive) { PanelController.shared.delete(item) }
    }
}
