/// Sets or removes a Task's Deadline.
public struct SetTaskDeadline: Command, Hashable {
    public static let name = "set_task_deadline"
    public static let summary = """
        Set the Deadline of a Task: the day by which it must be done, as YYYY-MM-DD. \
        Leave deadline out to remove it.
        """
    public static let argumentDescriptions = [
        "task": "The Task key (e.g. T-3) or the Task id.",
        "deadline": "The day as YYYY-MM-DD, e.g. 2026-12-31; omit it to remove the Deadline."
    ]

    public var task: String
    public var deadline: Day?

    public init(task: String, deadline: Day?) {
        self.task = task
        self.deadline = deadline
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Task {
        var edited = try context.state.task(referencedBy: task)
        if let deadline, !deadline.isValid {
            throw .validation(field: "deadline", message: "\(deadline) is not a valid day.")
        }
        edited.deadline = deadline
        context.state.tasks[edited.id] = edited
        return edited
    }
}
