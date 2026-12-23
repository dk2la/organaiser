/// Work with the pointer.
extension TaskActionsModel {
    /// A click opens the Task; with Command it selects it, with Shift it selects everything up to it.
    public func click(_ row: Row, modifiers: Set<KeyCombination.Modifier> = []) {
        update()
        menu = nil
        if modifiers.contains(.shift) {
            selection.highlight(row.task, in: row.group)
            selection.extendSelection()
        } else if modifiers.contains(.command) {
            selection.highlight(row.task, in: row.group)
            selection.toggleSelection()
        } else {
            open(row)
        }
    }

    /// The pointer moved to a row: the highlight follows it, so the keys act on the Task the user points at. Not
    /// while a menu or a peek belongs to another row, or while the palette acts on the highlighted one.
    public func point(at row: Row) {
        if dropMark != nil { dropMark = nil }  // A drag that ended without saying so.
        guard menu == nil, !isOpeningMenu, !isPeeking, !palette.isOpen, selection.highlight != row else { return }
        update()
        selection.highlight(row.task, in: row.group)
    }

    /// Return in the search field: on to the first Task found.
    public func enterSearchResults() {
        update()
        if selection.highlight == nil { moveHighlight(.down) }
    }

    /// Closes the peek, e.g. by a click beside it.
    public func stopPeeking() { isPeeking = false }
}
