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
public struct TaskProgress: Hashable, Codable, Sendable {
    public var completed: Int
    public var total: Int

    public init(completed: Int, total: Int) {
        self.completed = completed
        self.total = total
    }

    /// Counts Tasks by their Status categories. Canceled ones do not count, and nil means that none does.
    /// This is the one place that says what progress is.
    init?(of categories: some Sequence<StatusCategory>) {
        var completed = 0, total = 0
        for category in categories where category != .canceled {
            total += 1
            if category == .completed { completed += 1 }
        }
        guard total > 0 else { return nil }
        self.init(completed: completed, total: total)
    }
}
