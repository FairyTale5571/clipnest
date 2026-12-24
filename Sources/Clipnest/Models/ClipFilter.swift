import Foundation

struct ClipFilter: Equatable {
    var query = ""
    var tab: PanelTab = .history
    var kind: ClipKind?
}


/// Which part of the history the panel shows.
enum PanelTab: Hashable {
    case history
    case pinboard(UUID)
}
