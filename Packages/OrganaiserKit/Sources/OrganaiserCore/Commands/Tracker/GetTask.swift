/// One Task with everything its detail view shows.
public struct GetTask: Query {
    public static let name = "get_task"
    public static let summary = """
        Get one Task by its Task key (e.g. T-3), any earlier key it had before it moved (an alias), \
        or its id, with its Status, its labels and the Note it was generated from. \
        A key and its aliases return the same Task.
        """
    public static let argumentDescriptions = [
        "task": "The Task key (e.g. T-3), an earlier key of the Task, or the Task id."
    ]

    public var task: String

    public init(task: String) {
        self.task = task
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> TaskDetails {
        let task = try context.state.task(referencedBy: task)
        guard let status = context.state.status(of: task) else { throw .notFound("The Task’s Status") }
        let note = task.noteID.flatMap { context.state.notes[$0] }.flatMap { $0.isInTrash ? nil : $0 }
        return TaskDetails(
            task: context.state.withVisibleLabels(task), status: status, labels: context.state.labels(of: task),
            note: note)
    }
}

/// A Task and the records around it, as `GetTask` returns them.
public struct TaskDetails: Hashable, Codable, Sendable {
    public var task: Task
    public var status: Status
    /// The Task's labels, by name.
    public var labels: [TaskLabel]
    /// The Note the Task was generated from; nil when it has none, or the Note is gone or in Trash.
    public var note: Note?
}
