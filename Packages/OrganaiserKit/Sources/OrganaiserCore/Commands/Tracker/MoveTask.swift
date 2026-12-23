import Foundation

/// Moves a Task to another Status (a board column). Moving it into the category Completed or Canceled records
/// the time (`Task.doneAt`, `Task.canceledAt`); moving it out clears that.
public struct MoveTask: Command {
    public static let name = "move_task"
    public static let summary = """
        Move a Task to another Status (a board column). Its Status category says what that means: Completed \
        finishes the Task and Canceled drops it without finishing it (both record when), any other reopens it. \
        Get the Status ids and categories from list_statuses.
        """
    public static let argumentDescriptions = [
        "task": "The Task key (e.g. T-3) or the Task id.",
        "statusID": "The id of the Status to move the Task to, as list_statuses returns it."
    ]

    /// The Task key (e.g. "T-3") or the Task id.
    public var task: String
    public var statusID: Status.ID

    public init(task: String, statusID: Status.ID) {
        self.task = task
        self.statusID = statusID
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Task {
        var task = try context.state.task(referencedBy: task)
        let status = try context.state.status(withID: statusID)
        guard task.statusID != status.id else { return task }
        task.enter(status, at: context.now)
        context.state.tasks[task.id] = task
        return task
    }
}
