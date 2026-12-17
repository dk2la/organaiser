/// Moves a Task to Trash. It leaves the board, lists and search but keeps its Task key, which is never reused.
public struct DeleteTask: Command {
    public static let name = "delete_task"
    public static let summary = """
        Delete a Task: move it to Trash, where it can be restored (restore_from_trash) or deleted permanently. \
        Its Task key is never reused.
        """
    public static let argumentDescriptions = [
        "task": "The Task key (e.g. T-3), one of its earlier keys, or the Task id."
    ]

    public var task: String

    public init(task: String) {
        self.task = task
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Task {
        var deleted = try context.state.task(referencedBy: task)
        deleted.deletedAt = context.now
        deleted.deletedWithProject = nil
        context.state.tasks[deleted.id] = deleted
        return deleted
    }
}
