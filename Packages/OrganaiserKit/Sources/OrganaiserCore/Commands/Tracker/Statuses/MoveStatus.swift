import Foundation

/// Moves a Status to another place on the board. Backlog stays first and Done stays last.
public struct MoveStatus: Command {
    public static let name = "move_status"
    public static let summary = """
        Moves a Status (a board column) to another place in the board order. \
        Backlog always stays first and Done always stays last, so they cannot be moved \
        and other Statuses can only move between them.
        """
    public static let argumentDescriptions = [
        "statusID": "The id of the Status to move (from list_statuses).",
        "position": """
            The 0-based place the Status takes in the board order (Backlog is 0). \
            Must be from 1 to the number of Statuses minus 2.
            """
    ]

    public var statusID: Status.ID
    public var position: Int

    public init(statusID: Status.ID, position: Int) {
        self.statusID = statusID
        self.position = position
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> [Status] {
        let status = try context.state.status(withID: statusID)
        if let role = status.role {
            throw .validation(
                field: "statusID",
                message: "“\(status.name)” always stays \(role == .backlog ? "first" : "last") on the board. "
                    + "Move the other Statuses instead."
            )
        }
        var ordered = context.state.orderedStatuses
        let allowed = TrackerState.movablePositions(count: ordered.count)
        guard allowed.contains(position) else {
            throw .validation(
                field: "position",
                message: "A Status stays between Backlog and Done: use a position from "
                    + "\(allowed.lowerBound) to \(allowed.upperBound)."
            )
        }
        ordered.removeAll { $0.id == status.id }
        ordered.insert(status, at: position)
        context.state.setStatusOrder(ordered)
        return context.state.orderedStatuses
    }
}
