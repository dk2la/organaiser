import Foundation

/// Adds a Status to a category, by default as its last one.
public struct CreateStatus: Command {
    public static let name = "create_status"
    public static let summary = """
        Adds a Status (a board column) to a Status category. The category says what the Status means: backlog, \
        unstarted, started, completed or canceled; the categories always keep this order on the board. \
        Statuses are one set for all Projects, and their names are unique (case-insensitive).
        """
    public static let argumentDescriptions = [
        "name": "The Status name, e.g. “Review”.",
        "category": "The Status category, e.g. started for “Review”.",
        "position": """
            Optional 0-based place among the Statuses of the category (0 is first). \
            Omit to add it as the last one.
            """
    ]

    public var name: String
    public var category: StatusCategory
    public var position: Int?

    public init(name: String, category: StatusCategory, position: Int? = nil) {
        self.name = name
        self.category = category
        self.position = position
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Status {
        let name = try context.state.validatedStatusName(name)
        var siblings = context.state.statuses(in: category)
        let index = position ?? siblings.count
        try TrackerState.checkStatusPosition(index, in: 0...siblings.count)
        let status = Status(
            id: context.newID(), name: name, position: (siblings.last?.position ?? -1) + 1, category: category)
        context.state.statuses[status.id] = status
        if index < siblings.count {
            siblings.insert(status, at: index)
            context.state.setStatusOrder(siblings)
        }
        return context.state.statuses[status.id] ?? status
    }
}
