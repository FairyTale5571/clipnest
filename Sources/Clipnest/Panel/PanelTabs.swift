import AppKit
import SwiftUI

struct TabChip: View {
    let title: String
    let systemImage: String?
    let color: NSColor?
    let active: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let color {
                    Circle().fill(Color(nsColor: color)).frame(width: 9, height: 9)
                } else if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 11, weight: .semibold))
                }
                Text(title).font(.system(size: 12, weight: .medium)).lineLimit(1)
            }
            .padding(.horizontal, 11)
            .frame(height: 26)
            .background(Capsule().fill(active ? Color.primary.opacity(0.16) : Color.primary.opacity(0.05)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct PinboardChip: View {
    @EnvironmentObject var state: PanelState
    @EnvironmentObject var store: Store
    let pinboard: Pinboard
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        if state.editingPinboard == pinboard.id {
            HStack(spacing: 6) {
                Circle().fill(Color(nsColor: pinboard.color)).frame(width: 9, height: 9)
                TextField(L("Название"), text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 130)
                    .focused($focused)
                    .onSubmit { commit() }
            }
            .padding(.horizontal, 11)
            .frame(height: 26)
            .background(Capsule().stroke(Color.accentColor, lineWidth: 1.5))
            .onAppear {
                draft = pinboard.name
                DispatchQueue.main.async { focused = true }
            }
            .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
        } else {
            TabChip(title: pinboard.name, systemImage: nil, color: pinboard.color,
                    active: state.tab == .pinboard(pinboard.id)) {
                state.tab = .pinboard(pinboard.id)
            }
            .contextMenu {
                Button(L("Переименовать")) { state.editingPinboard = pinboard.id }
                Menu(L("Цвет")) {
                    ForEach(Pinboard.palette.indices, id: \.self) { i in
                        Button {
                            store.setPinboardColor(pinboard.id, colorIndex: i)
                        } label: {
                            if i == pinboard.colorIndex { Label(Pinboard.paletteNames[i], systemImage: "checkmark") }
                            else { Text(Pinboard.paletteNames[i]) }
                        }
                    }
                }
                Divider()
                Button(L("Удалить пинборд"), role: .destructive) {
                    if state.tab == .pinboard(pinboard.id) { state.tab = .history }
                    store.deletePinboard(pinboard.id)
                }
            }
        }
    }

    private func commit() {
        guard state.editingPinboard == pinboard.id else { return }
        store.renamePinboard(pinboard.id, to: draft)
        state.editingPinboard = nil
        state.focusToken = UUID()
    }
}
