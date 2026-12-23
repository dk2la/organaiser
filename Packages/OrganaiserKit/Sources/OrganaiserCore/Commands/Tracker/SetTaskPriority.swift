/// Sets or removes a Task's priority.
public struct SetTaskPriority: Command {
    public static let name = "set_task_priority"
    public static let summary = "Set a Task's priority to low, medium, high or urgent; leave priority out to remove it."
    public static let argumentDescriptions = [
        "task": "The Task key (e.g. T-3) or the Task id.",
        "priority": "low, medium, high or urgent; omit it to remove the priority."
    ]

    public var task: String
    public var priority: Priority?

    public init(task: String, priority: Priority?) {
        self.task = task
        self.priority = priority
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Task {
        var edited = try context.state.task(referencedBy: task)
        edited.priority = priority
        context.state.tasks[edited.id] = edited
        return edited
    }
}
