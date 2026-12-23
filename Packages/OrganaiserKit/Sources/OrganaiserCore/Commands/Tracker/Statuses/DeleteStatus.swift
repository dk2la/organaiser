import Foundation

/// Deletes a Status. Its Tasks move to the first remaining Status of the same category in its set.
/// The only Status in a category cannot be deleted.
public struct DeleteStatus: Command {
    public static let name = "delete_status"
    public static let summary = """
        Deletes a Status (a board column) and moves its Tasks to the first remaining Status of the same category, \
        so no Task disappears or changes its meaning. The only Status in a category cannot be deleted (rename it \
        instead). The deletion can be undone from the Activity log, which restores the Status and puts its Tasks back.
        """
    public static let argumentDescriptions = [
        "statusID": "The id of the Status to delete (from list_statuses)."
    ]

    public var statusID: Status.ID

    public init(statusID: Status.ID) {
        self.statusID = statusID
    }

    public func execute(in context: inout CommandContext) throws(CommandError) {
        let status = try context.state.statusToChange(withID: statusID)
        let target = try context.state.otherStatus(inCategoryOf: status)
        for var task in context.state.tasks.values where task.statusID == status.id {
            task.statusID = target.id
            context.state.tasks[task.id] = task
        }
        context.state.statuses[status.id] = nil
    }
}
