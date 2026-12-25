import Foundation

/// The Statuses of a Project, or of the Tasks without a Project, in board order.
public struct ListStatuses: Query {
    public static let name = "list_statuses"
    public static let summary = """
        Lists the Statuses (board columns) of one Project, or of the Tasks without a Project, in board order with \
        their ids, names and Status categories. Each Project has its own Statuses. \
        New Tasks land in the first Status of the category backlog. A Task in backlog, unstarted or started is \
        open; completed means finished, canceled means dropped without finishing it. \
        A Task marked as a duplicate (add_relation) is in the reserved canceled Status Duplicate, which is not listed \
        because no Task can be moved to it.
        """

    public static let argumentDescriptions = [
        "projectKey": """
            The Project key (any case) of the Project whose Statuses to list; omit for the Tasks without a Project.
            """
    ]

    /// The Project whose set to list; nil for the set of Tasks without a Project.
    public var projectKey: String?

    public init(projectKey: String? = nil) {
        self.projectKey = projectKey
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> [Status] {
        context.state.statuses(of: try context.state.statusSet(ofProjectWithKey: projectKey))
    }
}
