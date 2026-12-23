import Foundation

/// What a row or card offers by itself: its menu, completing it with one gesture, and dragging it.
extension TaskActionsModel {
    /// The Tasks an action is for: the selected ones, or else the highlighted one. A row the user pointed at counts
    /// alone unless it is selected.
    func target(on row: Row?) -> [Task.ID] {
        guard let row, !selection.isSelected(row.task) else { return selection.target }
        return [row.task]
    }

    // MARK: The menu of a row

    /// The menu of a long press: `taskActions(on:)` without what does nothing on a touch screen, which is peeking
    /// and the steps that lead nowhere. Run them with `perform(_:on:)`.
    public func touchActions(on row: Row) -> [[AppAction]] {
        let useless = Set(ActionGroup.order.actions).subtracting(steps(for: row)).union([.peek])
        return taskActions(on: row).map { $0.filter { !useless.contains($0) } }.filter { !$0.isEmpty }
    }

    /// The ways to another place in the Manual order that lead somewhere.
    private func steps(for row: Row) -> [AppAction] {
        guard canReorder, let tasks = openGroups.first(where: { $0.id == row.group })?.tasks,
              let index = tasks.firstIndex(of: row.task) else { return [] }
        return (index > 0 ? [.moveUp, .moveToTop] : []) + (index < tasks.count - 1 ? [.moveDown, .moveToBottom] : [])
    }

    // MARK: Completing

    /// Moves an open Task to the first Completed Status of its set, and a closed one back to the first Unstarted one.
    public func toggleCompleted(on row: Row) {
        enqueue { [self] in
            guard let task = task(row.task), let status = status(of: task) else { return }
            await run(MoveTask(task: task.id.uuidString, category: status.category.isClosed ? .unstarted : .completed))
        }
    }

    // MARK: Dragging

    /// Whether the user can put Tasks into another order here: only in the Manual order.
    public var canReorder: Bool {
        !search.isSearching && (tracker.options.settings.query.ordering ?? Choice(.manual)) == Choice(.manual)
    }

    /// Puts rows of a group, or of a part of one, at another place in it, given as a list reports a drag. They are
    /// there at once, and stored after the changes before it. Closed Tasks stay where they are, after the open ones.
    public func moveRows(_ rows: IndexSet, to destination: Int, in part: GroupPart) {
        let open = part.tasks.filter { status(of: $0)?.category.isClosed != true }
        let destination = min(destination, open.count)
        let moved = rows.filter(open.indices.contains).map { open[$0] }
        let before = open[..<destination].filter { !moved.contains($0) }
        let after = open[destination...].filter { !moved.contains($0) }
        let order = before + moved + after
        guard canReorder, !moved.isEmpty, order != open else { return }
        tracker.showOrder(order + part.tasks.filter { !open.contains($0) }, in: part)
        let command = ReorderTasks(
            moved.map(\.id.uuidString), after: before.last?.id.uuidString,
            before: before.isEmpty ? after.first?.id.uuidString : nil)
        enqueue { [self] in await run(command) }
    }
}
