import Foundation

/// Puts the Tasks of a view in order.
struct TaskSorter {
    /// Lower comes first; equal Tasks are in the user's own order.
    private let rank: (Task) -> Double

    init(_ ordering: TaskOrdering, in context: ViewContext) {
        let state = context.state
        switch ordering {
        case .manual:
            rank = { task in
                guard state.status(of: task)?.category.isClosed ?? false else { return -.infinity }
                // A Task without a closing time (data from before it was recorded) counts as just closed.
                return -(task.closedAt ?? .distantFuture).timeIntervalSinceReferenceDate
            }
        case .priority:
            let ranks = Dictionary(uniqueKeysWithValues: Priority.allCases.reversed().enumerated().map {
                ($1, Double($0))
            })
            rank = { $0.priority.flatMap { ranks[$0] } ?? .infinity }
        case .deadline: rank = { Self.rank($0.deadline) }
        case .plannedDate: rank = { Self.rank($0.plannedDate) }
        case .created: rank = { -$0.createdAt.timeIntervalSinceReferenceDate }
        case .updated:
            let changes = state.lastChangesOfTasks()
            rank = { -(changes[$0.id] ?? $0.createdAt).timeIntervalSinceReferenceDate }
        case .status:
            // By category, then by the place within the Task's own set.
            var ranks: [Status.ID: Double] = [:]
            for set in Dictionary(grouping: context.statuses, by: \.projectID).values {
                for (place, status) in set.enumerated() {
                    let category = StatusCategory.allCases.firstIndex(of: status.category) ?? 0
                    ranks[status.id] = Double(category * 10_000 + place)
                }
            }
            rank = { state.status(of: $0).flatMap { ranks[$0.id] } ?? .infinity }
        }
    }

    func sorted(_ tasks: [Task]) -> [Task] {
        tasks.enumerated()
            .map { Key(rank: rank($1), order: ManualOrder(of: $1), index: $0) }
            .sorted(by: Key.isBefore)
            .map { tasks[$0.index] }
    }

    private static func rank(_ day: Day?) -> Double {
        day.map { Double(($0.year * 100 + $0.month) * 100 + $0.day) } ?? .infinity
    }

    /// Sorted instead of the Tasks themselves, which are large to move around.
    private struct Key {
        var rank: Double
        var order: ManualOrder
        var index: Int

        static func isBefore(_ lhs: Key, _ rhs: Key) -> Bool {
            (lhs.rank, lhs.order) < (rhs.rank, rhs.order)
        }
    }
}

private extension TrackerState {
    /// When each Task was last changed by a command, according to the Activity log. Moving it in the Manual order
    /// says nothing about the Task, so it does not count.
    func lastChangesOfTasks() -> [Task.ID: Date] {
        var result: [Task.ID: Date] = [:]
        // The log is sorted oldest first.
        for entry in activityLog {
            for change in entry.changes {
                guard let task = change.after?.task else { continue }
                if let before = change.before?.task, before.reorderedOnly(to: task) { continue }
                result[task.id] = entry.time
            }
        }
        return result
    }
}
