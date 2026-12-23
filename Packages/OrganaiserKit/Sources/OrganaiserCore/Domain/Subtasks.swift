import Foundation

/// A Task as others name it: the parent or a subtask of a Task.
public struct TaskSummary: Identifiable, Hashable, Codable, Sendable {
    public var id: Task.ID
    public var key: TaskKey
    public var title: String
    public var status: Status

    public init(id: Task.ID, key: TaskKey, title: String, status: Status) {
        self.id = id
        self.key = key
        self.title = title
        self.status = status
    }
}

/// How much of a Task's subtasks, of an epic or of a milestone is done.
public struct TaskProgress: Hashable, Sendable {
    public var completed: Int
    public var total: Int
    /// Whether the numbers are estimate points; otherwise they are Tasks.
    public var isInPoints: Bool

    public init(completed: Int, total: Int, isInPoints: Bool = false) {
        self.completed = completed
        self.total = total
        self.isInPoints = isInPoints
    }

    /// Adds up Tasks. Canceled ones do not count, and nil means that none does.
    /// This is the one place that says what progress is.
    ///
    /// It is in points as soon as one of the Tasks is of a Project with estimates; a Task of another Project then
    /// counts as 1. While the points come to nothing (no Task has an estimate, and those do not count) it is in Tasks,
    /// because "0 of 0" says nothing.
    init?(of tasks: some Sequence<CountedTask>) {
        var number = TaskProgress(completed: 0, total: 0)
        var points = TaskProgress(completed: 0, total: 0)
        for task in tasks where task.category != .canceled {
            points.isInPoints = points.isInPoints || task.isEstimated
            number.total += 1
            points.total += task.amount
            guard task.category == .completed else { continue }
            number.completed += 1
            points.completed += task.amount
        }
        guard number.total > 0 else { return nil }
        self = points.isInPoints && points.total > 0 ? points : number
    }

    /// What progress needs to know about a Task.
    struct CountedTask {
        var category: StatusCategory
        /// See `TrackerState.amount(of:)`.
        var amount: Int
        /// Whether its Project uses estimates.
        var isEstimated: Bool
    }
}

extension TaskProgress: Codable {
    private enum CodingKeys: String, CodingKey {
        case completed, total, isInPoints
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        completed = try container.decode(Int.self, forKey: .completed)
        total = try container.decode(Int.self, forKey: .total)
        isInPoints = try container.decodeIfPresent(Bool.self, forKey: .isInPoints) ?? false
    }

    /// Mentions points only where there are some.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(completed, forKey: .completed)
        try container.encode(total, forKey: .total)
        if isInPoints { try container.encode(true, forKey: .isInPoints) }
    }
}
