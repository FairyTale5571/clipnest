import SwiftUI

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
        if !state.query.isEmpty || state.kindFilter != nil { return L("Ничего не найдено") }
        if case .pinboard = state.tab { return L("Пинборд пуст") }
        return L("История пуста")
    }

    private var subtitle: String {
        if !state.query.isEmpty || state.kindFilter != nil { return L("Попробуйте другой запрос или тип") }
        if case .pinboard = state.tab { return L("Добавляйте записи через контекстное меню карточки") }
        return L("Скопируйте что-нибудь — оно появится здесь")
    }
}
