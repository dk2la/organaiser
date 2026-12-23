import Foundation

/// The actions for Saved views: for the open view, by key, palette and menu, and for one pointed at in the sidebar.
/// They wait their turn like the changes to Tasks, so `⌥V` and right after it `⌥F` saves the view and pins it.
extension TaskActionsModel {
    // MARK: Which there are

    /// The actions for a Saved view, in the groups a menu shows.
    public func savedViewActions(for id: SavedView.ID) -> [[AppAction]] {
        guard let view = tracker.savedViews.first(where: { $0.id == id }) else { return [] }
        let pinned = tracker.pinnedViews.map(\.id)
        var moves: [AppAction] = []
        if view.isPinned, pinned.first != id { moves.append(.moveViewUp) }
        if view.isPinned, pinned.last != id { moves.append(.moveViewDown) }
        let hasChanges = tracker.view == .saved(id) && tracker.hasUnsavedViewChanges
        return [
            hasChanges ? [.saveViewChanges, .resetView] : [], [.pinView, .editView, .duplicateView], moves,
            [.deleteView]
        ].filter { !$0.isEmpty }
    }

    /// The actions for the open view, in the groups a menu shows. The results of a search cannot be saved.
    public var openViewActions: [[AppAction]] {
        guard !search.isSearching else { return [] }
        return [[.saveView]] + (tracker.savedView.map { savedViewActions(for: $0.id) } ?? [])
    }

    /// The title of `action` for a Saved view, or else for the open view: a pinned one can be unpinned.
    public func title(of action: AppAction, savedView id: SavedView.ID? = nil) -> String {
        let view = id.map { id in tracker.savedViews.first { $0.id == id } } ?? tracker.savedView
        return action == .pinView && view?.isPinned == true ? "Unpin from Sidebar" : action.title
    }

    // MARK: Running them

    /// Carries out `action` on a Saved view, open or not.
    public func perform(_ action: AppAction, onSavedView id: SavedView.ID) {
        palette.close()
        enqueue { [self] in await change(id, with: action) }
    }

    /// Carries out `action` on the open view. False when it is not for views.
    func performOnOpenView(_ action: AppAction) -> Bool {
        guard action.group == .savedView else { return false }
        guard !search.isSearching else {
            notice = "The results of a search cannot be saved as a view."
            return true
        }
        let id = tracker.savedView?.id
        enqueue { [self] in
            if action == .saveView {
                await saveView()
            } else if let id = id ?? tracker.savedView?.id {  // It may have been saved meanwhile.
                await change(id, with: action)
            } else {
                notice = "This view is not saved yet." + Self.hint("\(AppAction.saveView.readableKeys[0]) saves it.")
            }
        }
        return true
    }

    private func saveView() async {
        if let view = await tracker.saveView() { notice = "Saved as “\(view.name)”.\(Self.pinHint)" }
        update()
    }

    private func change(_ id: SavedView.ID, with action: AppAction) async {
        guard let view = tracker.savedViews.first(where: { $0.id == id }) else { return }
        notice = nil
        switch action {
        case .saveViewChanges where tracker.view == .saved(id): await tracker.saveViewChanges()
        case .resetView where tracker.view == .saved(id): tracker.resetView()
        case .pinView: await tracker.setPinned(!view.isPinned, for: id)
        case .editView: savedViewEditor = SavedViewEditorModel(view, tracker: tracker)
        case .duplicateView: await duplicate(id)
        case .moveViewUp: await move(id, by: -1)
        case .moveViewDown: await move(id, by: 1)
        case .deleteView: await delete(view)
        default: break
        }
        update()
    }

    private func duplicate(_ id: SavedView.ID) async {
        guard let copy = await tracker.duplicateSavedView(id) else { return }
        navigator.show(.tracker)
        notice = "Made “\(copy.name)”.\(Self.pinHint)"
    }

    private func delete(_ view: SavedView) async {
        guard await tracker.deleteSavedView(view.id) else { return }
        notice = "Deleted “\(view.name)”." + Self.hint(
            "\(AppAction.undo.readableKeys[0]) brings it back.", onPhone: "The Activity log can bring it back.")
    }

    private static var pinHint: String { hint("\(AppAction.pinView.readableKeys[0]) pins it to the sidebar.") }

    /// What the user can do next: with the keyboard, or on the iPhone.
    private static func hint(_ text: String, onPhone phoneText: String? = nil) -> String {
        #if os(macOS)
        " " + text
        #else
        phoneText.map { " " + $0 } ?? ""
        #endif
    }

    // MARK: Ordering

    private func move(_ id: SavedView.ID, by step: Int) async {
        let pinned = tracker.pinnedViews.map(\.id)
        guard let index = pinned.firstIndex(of: id), pinned.indices.contains(index + step) else { return }
        await move(id, onto: pinned[index + step])
    }

    /// Puts a Saved view that was dragged to a pinned one in its place. False when it is no other Saved
    /// view.
    public func dropSavedView(_ id: SavedView.ID, on target: SavedView.ID) -> Bool {
        guard id != target, tracker.savedViews.contains(where: { $0.id == id }) else { return false }
        enqueue { [self] in await move(id, onto: target) }
        return true
    }

    /// Moves a row of the list of pinned views the way SwiftUI reports it: `offset` counts the rows before the move.
    public func movePinnedViews(from offsets: IndexSet, to offset: Int) {
        let pinned = tracker.pinnedViews.map(\.id)
        guard let source = offsets.first, pinned.indices.contains(source) else { return }
        let end = offset > source ? offset - 1 : offset
        guard pinned.indices.contains(end) else { return }
        _ = dropSavedView(pinned[source], on: pinned[end])
    }

    /// Whether a Saved view dropped on `target` goes below it: it does when it comes from above.
    public func dropsBelow(_ id: SavedView.ID, on target: SavedView.ID) -> Bool {
        let pinned = tracker.pinnedViews.map(\.id)
        guard let start = pinned.firstIndex(of: id), let end = pinned.firstIndex(of: target) else { return false }
        return start < end
    }

    private func move(_ id: SavedView.ID, onto target: SavedView.ID) async {
        if dropsBelow(id, on: target) {
            await tracker.moveSavedView(id, after: target)
        } else {
            await tracker.moveSavedView(id, before: target)
        }
    }
}
