import Foundation

/// Adds a Status to a category, by default as its last one.
public struct CreateStatus: Command {
    public static let name = "create_status"
    public static let summary = """
        Adds a Status (a board column) to a Status category. The category says what the Status means: backlog, \
        unstarted, started, completed or canceled; the categories always keep this order on the board. \
        Each Project has its own Statuses, and so do the Tasks without a Project; names are unique within one such \
        set (case-insensitive).
        """
    public static let argumentDescriptions = [
        "name": "The Status name, e.g. “Review”.",
        "category": "The Status category, e.g. started for “Review”.",
        "position": """
            Optional 0-based place among the Statuses of the category (0 is first). \
            Omit to add it as the last one.
            """,
        "projectKey": """
            The Project key (any case) of the Project to add the Status to; omit for the Tasks without a Project.
            """
    ]

    public var name: String
    public var category: StatusCategory
    public var position: Int?
    /// The Project whose set the Status is added to; nil for the set of Tasks without a Project.
    public var projectKey: String?

    public init(name: String, category: StatusCategory, position: Int? = nil, projectKey: String? = nil) {
        self.name = name
        self.category = category
        self.position = position
        self.projectKey = projectKey
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Status {
        let projectID = try context.state.statusSet(ofProjectWithKey: projectKey)
        let name = try context.state.validatedStatusName(name, in: projectID)
        var siblings = context.state.statuses(in: category, of: projectID)
        let index = position ?? siblings.count
        try TrackerState.checkStatusPosition(index, in: 0...siblings.count)
        let status = Status(
            id: context.newID(), name: name, position: (siblings.last?.position ?? -1) + 1, category: category,
            projectID: projectID)
        context.state.statuses[status.id] = status
        if index < siblings.count {
            siblings.insert(status, at: index)
            context.state.setStatusOrder(siblings)
        }
        return context.state.statuses[status.id] ?? status
    }
}
