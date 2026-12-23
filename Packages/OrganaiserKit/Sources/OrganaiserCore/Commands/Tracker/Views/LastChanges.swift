import Foundation

extension TrackerState {
    /// When each Task was last changed by a command, according to the Activity log. Moving it in the Manual order
    /// says nothing about the Task, so it does not count.
    func lastChangesOfTasks() -> [Task.ID: Date] {
        var result: [Task.ID: Date] = [:]
        // From the end of the log, so that only the last change of each Task is looked at closely.
        for entry in activityLog.reversed() {
            for change in entry.changes {
                guard let task = change.after?.task, result[task.id] == nil else { continue }
                if let before = change.before?.task, before.reorderedOnly(to: task) { continue }
                result[task.id] = entry.time
            }
        }
        return result
    }
}

/// The order of Tasks that a search finds equally good: the one changed last first, and those changed at the same
/// moment by Task key, so that the same search always gives the same list.
struct LastChangedFirst {
    private let changes: [Task.ID: Date]

    init(_ state: TrackerState) {
        changes = state.lastChangesOfTasks()
    }

    func isBefore(_ lhs: Task, _ rhs: Task) -> Bool {
        let left = changes[lhs.id] ?? lhs.createdAt, right = changes[rhs.id] ?? rhs.createdAt
        return left != right ? left > right : lhs.key < rhs.key
    }
}
