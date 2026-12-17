import Foundation

/// Puts a Task into another Status (board column).
public struct MoveTask: Command {
    public static let name = "move_task"
    public static let summary = "Move a Task to another Status (board column). Status ids come from list_board."
    public static let argumentDescriptions = [
        "task": "The Task key (e.g. T-3) or the Task id.",
        "statusID": "The id of the Status to move the Task to."
    ]

    public var task: String
    public var statusID: UUID

    public init(task: String, statusID: UUID) {
        self.task = task
        self.statusID = statusID
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Task {
        var moved = try context.state.task(referencedBy: task)
        guard context.state.statuses[statusID] != nil else { throw .notFound("The Status") }
        moved.statusID = statusID
        context.state.tasks[moved.id] = moved
        return moved
    }
}
