import Foundation

@MainActor
final class PanelState: ObservableObject {
    @Published var query = "" { didSet { pushFilter() } }
    @Published var tab: PanelTab = .history { didSet { selection = 0; scrollResetToken = UUID(); pushFilter() } }
    @Published var kindFilter: ClipKind? { didSet { selection = 0; scrollResetToken = UUID(); pushFilter() } }
    private var suspendPush = false
    @Published var selection = 0 { didSet { onSelectionChange?() } }
    @Published var cmdHeld = false
    @Published var focusToken = UUID()
    @Published var scrollResetToken = UUID()
    @Published var editingPinboard: UUID?

    var onSelectionChange: (() -> Void)?

    private func pushFilter() {
        guard !suspendPush else { return }
        Store.shared.setFilter(ClipFilter(query: query, tab: tab, kind: kindFilter))
    }

    func prepareForShow() {
        suspendPush = true
        defer { suspendPush = false; pushFilter() }
        query = ""
        tab = .history
        kindFilter = nil
        selection = 0
        cmdHeld = false
        editingPinboard = nil
        focusToken = UUID()
        scrollResetToken = UUID()
    }
}
