/// How much of some Tasks is done: those of an epic, of a milestone, or the subtasks of a Task.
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

extension TrackerState {
    /// How much of these Tasks is done; nil when none counts.
    func progress(of tasks: some Sequence<Task>) -> TaskProgress? {
        TaskProgress(of: tasks.lazy.compactMap { status(of: $0)?.category })
    }
}
