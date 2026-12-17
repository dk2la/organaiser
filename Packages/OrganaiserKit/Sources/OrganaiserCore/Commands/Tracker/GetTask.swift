/// One Task with everything its detail view shows.
public struct GetTask: Query {
    public static let name = "get_task"
    public static let summary = """
        Get one Task by its Task key (e.g. T-3), any earlier key it had before it moved (an alias), \
        or its id, with its Status. A key and its aliases return the same Task.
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
        guard let status = context.state.statuses[task.statusID] else { throw .notFound("The Task’s Status") }
        return TaskDetails(task: task, status: status)
    }
}

/// A Task and the records around it, as `GetTask` returns them.
public struct TaskDetails: Hashable, Codable, Sendable {
    public var task: Task
    public var status: Status
}
