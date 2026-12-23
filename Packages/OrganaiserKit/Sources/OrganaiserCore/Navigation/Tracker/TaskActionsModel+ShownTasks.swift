/// The Tasks on the screen, in the open view or among the results of the search.
extension TaskActionsModel {
    func task(_ id: Task.ID) -> Task? {
        search.isSearching
            ? search.results.lazy.map(\.task).first { $0.id == id }
            : tracker.groups.lazy.flatMap(\.allTasks).first { $0.id == id }
    }

    /// Those of the Tasks that are still on the screen.
    func tasks(_ ids: [Task.ID]) -> [Task] {
        guard ids.count > 1 else { return ids.compactMap(task) }
        let shown = search.isSearching ? search.results.map(\.task) : tracker.groups.flatMap(\.allTasks)
        let tasks = Dictionary(shown.map { ($0.id, $0) }) { first, _ in first }
        return ids.compactMap { tasks[$0] }
    }

    func status(of task: Task) -> Status? {
        search.isSearching
            ? search.results.first { $0.id == task.id }?.status
            : tracker.result?.status(of: task)
    }
}
