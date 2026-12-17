/// The board: one column per Status in order, each with its Tasks.
/// Optionally only the Tasks of one Project, or only untriaged Tasks (without a Project).
public struct ListBoard: Query {
    public static let name = "list_board"

    /// Show only the Tasks of the Project with this Project key (any case).
    public var projectKey: String?
    /// `true` shows only untriaged Tasks: those without a Project.
    public var untriaged: Bool?

    public init(projectKey: String? = nil, untriaged: Bool? = nil) {
        self.projectKey = projectKey
        self.untriaged = untriaged
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Board {
        let showsUntriaged = untriaged ?? false
        if showsUntriaged, projectKey != nil {
            throw .validation(
                field: "untriaged",
                message: "Filter the board by a Project or by untriaged Tasks, not both."
            )
        }
        let projectID = try projectKey.map { key throws(CommandError) in
            try context.state.requireProject(withKey: key).id
        }
        let shown = context.state.tasks.values.filter { task in
            if showsUntriaged { return task.projectID == nil }
            if let projectID { return task.projectID == projectID }
            return true
        }
        let tasksByStatus = Dictionary(grouping: shown, by: \.statusID)
        return Board(columns: context.state.orderedStatuses.map { status in
            let tasks = (tasksByStatus[status.id] ?? []).sorted {
                ($0.createdAt, $0.key.number) < ($1.createdAt, $1.key.number)
            }
            return BoardColumn(status: status, tasks: tasks)
        })
    }
}

public struct Board: Hashable, Sendable {
    public var columns: [BoardColumn]
}

public struct BoardColumn: Hashable, Sendable, Identifiable {
    public var status: Status
    /// The column's Tasks, oldest first.
    public var tasks: [Task]

    public var id: Status.ID { status.id }
}
