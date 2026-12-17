import Foundation

/// Moves a Task to another Status (a board column). Moving into the Done-role Status records
/// the completion time (`Task.doneAt`); moving out of it clears it.
public struct MoveTask: Command {
    public static let name = "move_task"
    public static let summary = """
        Move a Task to another Status (a board column). Moving it into Done records when it was completed; \
        moving it out of Done clears that. Get the Status ids from list_board.
        """
    public static let argumentDescriptions = [
        "task": "The Task key (e.g. T-3) or the Task id.",
        "statusID": "The id of the Status to move the Task to, as list_board returns it.",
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
        guard let status = context.state.statuses[statusID] else {
            throw .validation(field: "statusID", message: "There is no Status with the id \(statusID.uuidString).")
        }
        guard task.statusID != status.id else { return task }
        task.statusID = status.id
        task.doneAt = status.role == .done ? context.now : nil
        context.state.tasks[task.id] = task
        return task
    }
}
