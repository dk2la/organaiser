/// Sets or removes a Task's Planned date: the day the user intends to work on it.
public struct SetTaskPlannedDate: Command, Hashable {
    public static let name = "set_task_planned_date"
    public static let summary = """
        Set the Planned date of a Task: the day the user intends to work on it, as YYYY-MM-DD. \
        The user gets one morning notification listing that day's planned Tasks. \
        Leave plannedDate out to remove it.
        """
    public static let argumentDescriptions = [
        "task": "The Task key (e.g. T-3) or the Task id.",
        "plannedDate": "The day as YYYY-MM-DD, e.g. 2026-12-31; omit it to remove the Planned date."
    ]

    public var task: String
    public var plannedDate: Day?

    public init(task: String, plannedDate: Day?) {
        self.task = task
        self.plannedDate = plannedDate
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Task {
        var edited = try context.state.task(referencedBy: task)
        if let plannedDate, !plannedDate.isValid {
            throw .validation(field: "plannedDate", message: "\(plannedDate) is not a valid day.")
        }
        edited.plannedDate = plannedDate
        context.state.tasks[edited.id] = edited
        return edited
    }
}
