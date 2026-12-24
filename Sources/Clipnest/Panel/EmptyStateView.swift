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
