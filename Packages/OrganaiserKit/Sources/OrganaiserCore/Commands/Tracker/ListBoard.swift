/// The board: one column per Status in order, each with its Tasks.
public struct ListBoard: Query {
    public static let name = "list_board"

    public init() {}

    public func execute(in context: inout CommandContext) throws(CommandError) -> Board {
        let tasksByStatus = Dictionary(grouping: context.state.tasks.values, by: \.statusID)
        let today = Day(containing: context.now, in: context.timeZone)
        return Board(today: today, columns: context.state.orderedStatuses.map { status in
            let tasks = (tasksByStatus[status.id] ?? []).sorted {
                ($0.createdAt, $0.key.number) < ($1.createdAt, $1.key.number)
            }
            return BoardColumn(status: status, tasks: tasks)
        })
    }
}

public struct Board: Hashable, Sendable {
    /// The current day in the user's time zone, for Deadline marks.
    public var today: Day
    public var columns: [BoardColumn]

    /// Whether `task` is overdue or due soon (see `DeadlineMark`); Tasks in the Done Status are never marked.
    public func deadlineMark(for task: Task) -> DeadlineMark? {
        let status = columns.first { $0.status.id == task.statusID }?.status
        return DeadlineMark.mark(deadline: task.deadline, today: today, isDone: status?.role == .done)
    }
}

public struct BoardColumn: Hashable, Sendable, Identifiable {
    public var status: Status
    /// The column's Tasks, oldest first.
    public var tasks: [Task]

    public var id: Status.ID { status.id }
}
