import AppKit
import SwiftUI

struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

struct PanelView: View {
    @EnvironmentObject var state: PanelState
    @EnvironmentObject var store: Store
    @FocusState private var searchFocused: Bool

    var body: some View {
        let list = store.results
        VStack(spacing: 12) {
            TopBar(searchFocused: $searchFocused)
            if list.isEmpty {
                EmptyStateView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 16) {
                            ForEach(Array(list.enumerated()), id: \.element.id) { idx, item in
                                CardView(item: item, index: idx, selected: idx == state.selection)
                                    .id(item.id)
                                    .onTapGesture(count: 2) { PanelController.shared.paste(item) }
                                    .simultaneousGesture(TapGesture().onEnded { state.selection = idx })
                                    .contextMenu { CardMenu(item: item) }
                                    .onDrag { DragProvider.provider(for: item) }
                                    .onAppear { store.loadMoreIfNeeded(currentIndex: idx) }
                            }
                        }
                        .padding(.horizontal, 24)
                        .padding(.vertical, 8)
                    }
                    .onChange(of: state.selection) { _, new in
                        guard list.indices.contains(new) else { return }
                        withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(list[new].id, anchor: .center) }
                    }
                    .onChange(of: state.scrollResetToken) { _, _ in
                        if let first = list.first { proxy.scrollTo(first.id, anchor: .leading) }
                    }
                }
            }
        }
        .padding(.top, 14)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(VisualEffectBackground())
        .overlay(alignment: .top) { Rectangle().fill(Color.primary.opacity(0.12)).frame(height: 0.5) }
        .onChange(of: state.focusToken) { _, _ in searchFocused = true }
        .onChange(of: state.query) { _, _ in state.selection = 0 }
        .onAppear { searchFocused = true }
    }
}

// MARK: - Top bar

struct TopBar: View {
    @EnvironmentObject var state: PanelState
    @EnvironmentObject var store: Store
    @EnvironmentObject var settings: AppSettings
    var searchFocused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Поиск", text: $state.query)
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
                    TabChip(title: "История", systemImage: "clock", color: nil, active: state.tab == .history) {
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
                    .help("Новый пинборд")
                }
                .padding(.vertical, 2)
            }

            Spacer(minLength: 0)

            if settings.paused {
                Label("Пауза", systemImage: "pause.circle.fill")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.orange)
            }

            Menu {
                Button("Все типы") { state.kindFilter = nil }
                Divider()
                ForEach(ClipKind.allCases) { k in
                    Button { state.kindFilter = k } label: { Label(k.pluralTitle, systemImage: k.symbol) }
                }
            } label: {
                Label(state.kindFilter?.pluralTitle ?? "Все типы",
                      systemImage: state.kindFilter?.symbol ?? "line.3.horizontal.decrease.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Menu {
                Button(settings.paused ? "Возобновить сбор" : "Приостановить сбор") { settings.paused.toggle() }
                Button("Настройки…") { AppDelegate.shared.openSettings() }
                Divider()
                Button("Выйти из Clipnest") { NSApp.terminate(nil) }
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
                TextField("Название", text: $draft)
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
                Button("Переименовать") { state.editingPinboard = pinboard.id }
                Menu("Цвет") {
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
                Button("Удалить пинборд", role: .destructive) {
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

struct EmptyStateView: View {
    @EnvironmentObject var state: PanelState

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 34, weight: .light)).foregroundStyle(.secondary)
            Text(title).font(.system(size: 15, weight: .semibold))
            Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }

    private var icon: String {
        if !state.query.isEmpty || state.kindFilter != nil { return "magnifyingglass" }
        if case .pinboard = state.tab { return "pin" }
        return "doc.on.clipboard"
    }

    private var title: String {
        if !state.query.isEmpty || state.kindFilter != nil { return "Ничего не найдено" }
        if case .pinboard = state.tab { return "Пинборд пуст" }
        return "История пуста"
    }

    private var subtitle: String {
        if !state.query.isEmpty || state.kindFilter != nil { return "Попробуйте другой запрос или тип" }
        if case .pinboard = state.tab { return "Добавляйте записи через контекстное меню карточки" }
        return "Скопируйте что-нибудь — оно появится здесь"
    }
}

// MARK: - Context menu & drag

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

@MainActor
enum DragProvider {
    static func provider(for item: ClipItem) -> NSItemProvider {
        switch item.kind {
        case .file:
            if let p = item.filePaths?.first, let provider = NSItemProvider(contentsOf: URL(fileURLWithPath: p)) {
                return provider
            }
        case .image:
            if let img = ThumbnailCache.fullImage(for: item) { return NSItemProvider(object: img) }
        case .link:
            if let t = item.text, let u = URL(string: t.trimmingCharacters(in: .whitespacesAndNewlines)) {
                return NSItemProvider(object: u as NSURL)
            }
        default:
            break
        }
        return NSItemProvider(object: (item.plainText ?? "") as NSString)
    }
}
