import Foundation

/// Backspace edits the search text, and deletes the selected item when the search is empty.
/// Erasing the search must not run on into deleting items, so held keys and quick extra presses are ignored.
struct BackspaceRule {
    enum Action { case editSearch, deleteItem, ignore }

    static let pause: TimeInterval = 0.6
    private var lastErase = -TimeInterval.infinity

    mutating func action(queryIsEmpty: Bool, isRepeat: Bool, at time: TimeInterval) -> Action {
        if !queryIsEmpty {
            lastErase = time
            return .editSearch
        }
        if isRepeat { return .ignore }
        if time - lastErase < Self.pause {
            lastErase = time
            return .ignore
        }
        return .deleteItem
    }
}
