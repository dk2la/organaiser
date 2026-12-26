import Foundation

/// Puts the Tasks of a view in order.
struct TaskSorter {
    /// A Task to put in order.
    struct Ranked {
        /// Lower comes first.
        var rank: Double
        var task: Task
    }

    /// Of a Task and its Status. Equal Tasks are in the user's own order.
    private let rank: (Task, Status) -> Double

    init(_ ordering: TaskOrdering, in context: ViewContext) {
        switch ordering {
        case .manual:
            rank = { task, status in
                guard status.category.isClosed else { return -.infinity }
                // A Task without a closing time (data from before it was recorded) counts as just closed.
                return -(task.closedAt ?? .distantFuture).timeIntervalSinceReferenceDate
            }
        case .priority:
            let ranks = Dictionary(uniqueKeysWithValues: Priority.allCases.reversed().enumerated().map {
                ($1, Double($0))
            })
            rank = { task, _ in task.priority.flatMap { ranks[$0] } ?? .infinity }
        case .deadline: rank = { task, _ in Self.rank(task.deadline) }
        case .plannedDate: rank = { task, _ in Self.rank(task.plannedDate) }
        case .created: rank = { task, _ in -task.createdAt.timeIntervalSinceReferenceDate }
        case .updated:
            let changes = context.state.log.lastChanges
            rank = { task, _ in -(changes[task.id] ?? task.createdAt).timeIntervalSinceReferenceDate }
        case .status:
            // By category, then by the place within the Task's own set.
            var ranks: [Status.ID: Double] = [:]
            for set in Dictionary(grouping: context.statuses, by: \.projectID).values {
                for (place, status) in set.enumerated() {
                    let category = StatusCategory.allCases.firstIndex(of: status.category) ?? 0
                    ranks[status.id] = Double(category * 10_000 + place)
                }
            }
            rank = { _, status in ranks[status.id] ?? .infinity }
        }
    }

    func rank(of task: Task, in status: Status) -> Double { rank(task, status) }

    /// `tasks` by rank. They are given in the user's own order.
    static func sorted(_ tasks: [Ranked]) -> [Task] {
        // Most views are in the user's own order, or nearly.
        guard zip(tasks, tasks.dropFirst()).contains(where: { $0.rank > $1.rank }) else { return tasks.map(\.task) }
        return tasks.enumerated()
            .sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }
            .map(\.element.task)
    }

    private static func rank(_ day: Day?) -> Double {
        day.map { Double(($0.year * 100 + $0.month) * 100 + $0.day) } ?? .infinity
    }
}
