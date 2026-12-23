/// Moves a Task to Trash with its subtasks at every depth. It leaves the board, lists and search but
/// keeps its Task key, which is never reused.
public struct DeleteTask: Command {
    public static let name = "delete_task"
    public static let summary = """
        Delete a Task: move it to Trash with its subtasks at every depth, where it can be restored with them \
        (restore_from_trash) or deleted permanently. \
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
        for id in TaskTree(context.state).allSubtasks(of: deleted.id) {
            guard var subtask = context.state.tasks[id] else { continue }
            subtask.deletedAt = context.now
            subtask.deletedWithProject = nil
            subtask.deletedWithTask = deleted.id
            context.state.tasks[id] = subtask
        }
        deleted.deletedAt = context.now
        deleted.deletedWithProject = nil
        deleted.deletedWithTask = nil
        context.state.tasks[deleted.id] = deleted
        return deleted
    }
}
