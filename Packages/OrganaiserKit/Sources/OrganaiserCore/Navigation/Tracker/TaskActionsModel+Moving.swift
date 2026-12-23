/// Changing the place of Tasks in the Manual order.
extension TaskActionsModel {
    /// Moves the target Tasks by one, or to the top or the bottom, as one change. Tasks picked from different places
    /// end up next to each other. Where nobody would see the new order it says why nothing happened.
    func move(_ action: AppAction, on row: Row?) {
        let chosen = Set(target(on: row))
        guard !chosen.isEmpty else { return }
        enqueue { [self] in
            guard let reason = obstacle(to: chosen) else { return await carryOut(action, chosen, on: row) }
            notice = reason
        }
    }

    private func carryOut(_ action: AppAction, _ chosen: Set<Task.ID>, on row: Row?) async {
        let groups = openGroups.filter { $0.tasks.contains(where: chosen.contains) }
        let tasks = chosen.filter { task in groups.contains { $0.tasks.contains(task) } }.map(\.uuidString)
        let isUp = action == .moveUp || action == .moveToTop
        guard !groups.allSatisfy({ isAtEnd(chosen, of: $0, top: isUp) }) else { return }
        if action == .moveToTop || action == .moveToBottom {
            await run(ReorderTasks(tasks, to: isUp ? .top : .bottom))
        } else {
            let group = row?.group ?? selection.highlight?.group
            guard let shared = groups.first(where: { $0.id == group && contains($0, chosen) })
                ?? groups.first(where: { contains($0, chosen) }) else {
                notice = "Tasks of different groups cannot move by one together. Select Tasks of one group."
                return
            }
            guard let neighbour = neighbour(of: chosen, in: shared.tasks, up: isUp)?.uuidString else { return }
            await run(isUp ? ReorderTasks(tasks, before: neighbour) : ReorderTasks(tasks, after: neighbour))
        }
        revealHighlight(isUp ? .up : .down)
    }

    /// Why the Tasks cannot be put into another order here; nil when they can.
    private func obstacle(to chosen: Set<Task.ID>) -> String? {
        if search.isSearching { return "Search results have no order of their own. Move the Task in a view." }
        if let orderingObstacle { return orderingObstacle }
        if !openGroups.contains(where: { $0.tasks.contains(where: chosen.contains) }) {
            return Self.closedTasksHaveNoOrder
        }
        return nil
    }

    static let closedTasksHaveNoOrder = "Closed Tasks are ordered by when they were closed."

    /// Why nothing can be put into another order in a view with this ordering.
    var orderingObstacle: String? {
        guard let ordering = tracker.options.settings.query.ordering, ordering.known != .manual else { return nil }
        let name = ordering.known?.name ?? "something else"
        return "Tasks move by hand only in the Manual order. This view is ordered by \(name)."
    }

    /// The groups with only the open Tasks, which are in the Manual order; the closed ones follow them.
    var openGroups: [TaskGroupRows] {
        tracker.groups.flatMap(\.parts).map { part in
            TaskGroupRows(id: part.id, tasks: part.tasks.filter { task in
                tracker.result?.status(of: task)?.category.isClosed != true
            }.map(\.id))
        }
    }

    private func contains(_ group: TaskGroupRows, _ chosen: Set<Task.ID>) -> Bool {
        chosen.isSubset(of: group.tasks)
    }

    private func isAtEnd(_ chosen: Set<Task.ID>, of group: TaskGroupRows, top: Bool) -> Bool {
        let count = group.tasks.count(where: chosen.contains)
        return (top ? group.tasks.prefix(count) : group.tasks.suffix(count)).allSatisfy(chosen.contains)
    }

    /// The Task to pass, or the one to line up at when the first of the chosen Tasks is at the end already.
    private func neighbour(of chosen: Set<Task.ID>, in tasks: [Task.ID], up isUp: Bool) -> Task.ID? {
        let tasks = isUp ? tasks : tasks.reversed()
        guard let first = tasks.firstIndex(where: chosen.contains) else { return nil }
        return first > 0 ? tasks[first - 1] : tasks.first { !chosen.contains($0) }
    }
}
