import Foundation

/// Adds a Status to the board. By default it goes just before Done.
public struct CreateStatus: Command {
    public static let name = "create_status"
    public static let summary = """
        Adds a Status (a board column). Statuses are one global ordered set for all Projects. \
        Backlog always stays first and Done always stays last, so a new Status goes between them; \
        by default just before Done. Status names are unique (case-insensitive).
        """
    public static let argumentDescriptions = [
        "name": "The Status name, e.g. “Review”.",
        "position": """
            Optional 0-based place on the board, counted in the current order with Backlog at 0. \
            Must be at least 1 and at most the index of Done (the new Status goes before Done). \
            Omit to add it just before Done.
            """
    ]

    public var name: String
    public var position: Int?

    public init(name: String, position: Int? = nil) {
        self.name = name
        self.position = position
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Status {
        let name = try context.state.validatedStatusName(name)
        var ordered = context.state.orderedStatuses
        let doneIndex = ordered.count - 1
        let index = position ?? doneIndex
        guard (1...max(1, doneIndex)).contains(index) else {
            throw .validation(
                field: "position",
                message: "A new Status goes between Backlog and Done: use a position from 1 to \(max(1, doneIndex))."
            )
        }
        let status = Status(id: context.newID(), name: name, position: index)
        ordered.insert(status, at: index)
        context.state.setStatusOrder(ordered)
        return status
    }
}
