import AppKit
import SwiftUI

struct TopBar: View {
    @EnvironmentObject var state: PanelState
    @EnvironmentObject var store: Store
    @EnvironmentObject var settings: AppSettings
    var searchFocused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L("Поиск"), text: $state.query)
                    .textFieldStyle(.plain)
                    .focused(searchFocused)
                if !state.query.isEmpty {
                    Button { state.query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(width: 240)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.08)))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    TabChip(title: L("История"), systemImage: "clock", color: nil, active: state.tab == .history) {
                        state.tab = .history
                    }
                    ForEach(store.pinboards) { pb in
                        PinboardChip(pinboard: pb)
                    }
                    Button {
                        let pb = store.addPinboard()
                        state.editingPinboard = pb.id
                    } label: {
                        Image(systemName: "plus").font(.system(size: 12, weight: .semibold))
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(Color.primary.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .help(L("Новый пинборд"))
                }
                .padding(.vertical, 2)
            }

            Spacer(minLength: 0)

            if settings.paused {
                Label(L("Пауза"), systemImage: "pause.circle.fill")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.orange)
            }

            Menu {
                Button(L("Все типы")) { state.kindFilter = nil }
                Divider()
                ForEach(ClipKind.allCases) { k in
                    Button { state.kindFilter = k } label: { Label(k.pluralTitle, systemImage: k.symbol) }
                }
            } label: {
                Label(state.kindFilter?.pluralTitle ?? L("Все типы"),
                      systemImage: state.kindFilter?.symbol ?? "line.3.horizontal.decrease.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Menu {
                Button(settings.paused ? L("Возобновить сбор") : L("Приостановить сбор")) { settings.paused.toggle() }
                Button(L("Настройки…")) { AppDelegate.shared.openSettings() }
                Divider()
                Button(L("Выйти из Clipnest")) { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis.circle").font(.system(size: 15))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 24)
    }
}
