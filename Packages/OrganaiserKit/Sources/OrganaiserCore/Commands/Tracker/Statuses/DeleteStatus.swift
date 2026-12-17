import Foundation

/// Deletes a Status. Its Tasks move to Backlog. Backlog and Done cannot be deleted.
public struct DeleteStatus: Command {
    public static let name = "delete_status"
    public static let summary = """
        Deletes a Status (a board column) and moves its Tasks to Backlog, so no Task disappears. \
        Backlog and Done cannot be deleted (rename them instead). The deletion can be undone from the \
        Activity log, which restores the Status and puts its Tasks back.
        """
    public static let argumentDescriptions = [
        "statusID": "The id of the Status to delete (from list_statuses)."
    ]

    public var statusID: Status.ID

    public init(statusID: Status.ID) {
        self.statusID = statusID
    }

    public func execute(in context: inout CommandContext) throws(CommandError) {
        let status = try context.state.status(withID: statusID)
        if let role = status.role { throw .protectedStatus(name: status.name, role: role) }
        guard let backlog = context.state.backlog else { throw .notFound("The Backlog Status") }

        for var task in context.state.tasks.values where task.statusID == status.id {
            task.statusID = backlog.id
            task.doneAt = nil
            context.state.tasks[task.id] = task
        }
        context.state.statuses[status.id] = nil
        context.state.setStatusOrder(context.state.orderedStatuses)
    }
}
