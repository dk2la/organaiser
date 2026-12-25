import Foundation

/// Moves a Status to another place within its category.
public struct MoveStatus: Command {
    public static let name = "move_status"
    public static let summary = """
        Moves a Status (a board column) to another place among the Statuses of its category. The categories keep \
        a fixed order: backlog, unstarted, started, completed, canceled. To move a Status to another category, \
        use set_status_category. Returns the Statuses of its Project (or of the Tasks without a Project) in board order.
        """
    public static let argumentDescriptions = [
        "statusID": "The id of the Status to move (from list_statuses).",
        "position": "The 0-based place the Status takes among the Statuses of its category (0 is first)."
    ]

    public var statusID: Status.ID
    public var position: Int

    public init(statusID: Status.ID, position: Int) {
        self.statusID = statusID
        self.position = position
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> [Status] {
        let status = try context.state.statusToChange(withID: statusID)
        var siblings = context.state.statuses(in: status.category, of: status.projectID).filter { $0.id != status.id }
        try TrackerState.checkStatusPosition(position, in: 0...siblings.count)
        siblings.insert(status, at: position)
        context.state.setStatusOrder(siblings)
        return context.state.statuses(of: status.projectID)
    }
}
