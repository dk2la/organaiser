/// The board: one column per Status in order, each with its Tasks.
public struct ListBoard: Query {
    public static let name = "list_board"
    public static let summary = "List the board: every Status in order with its Tasks, oldest first."

    public init() {}

    public func execute(in context: inout CommandContext) throws(CommandError) -> Board {
        let tasksByStatus = Dictionary(grouping: context.state.tasks.values, by: \.statusID)
        return Board(columns: context.state.orderedStatuses.map { status in
            let tasks = (tasksByStatus[status.id] ?? []).sorted {
                ($0.createdAt, $0.key.number) < ($1.createdAt, $1.key.number)
            }
            return BoardColumn(status: status, tasks: tasks)
        })
    }
}

public struct Board: Hashable, Codable, Sendable {
    public var columns: [BoardColumn]
}

public struct BoardColumn: Hashable, Codable, Sendable, Identifiable {
    public var status: Status
    /// The column's Tasks, oldest first.
    public var tasks: [Task]

    public var id: Status.ID { status.id }
}
