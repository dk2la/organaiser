import Foundation

/// The board: one column per Status in order, each with its Tasks.
/// The Done column shows only Tasks completed in the last `Board.recentlyDoneDays` days.
public struct ListBoard: Query {
    public static let name = "list_board"
    public static let summary = "List the board: every Status in order with its Tasks, oldest first."

    public init() {}

    public func execute(in context: inout CommandContext) throws(CommandError) -> Board {
        let tasksByStatus = Dictionary(grouping: context.state.tasks.values, by: \.statusID)
        let doneSince = Board.recentlyDoneStart(now: context.now, timeZone: context.timeZone)
        let today = Day(containing: context.now, in: context.timeZone)
        return Board(today: today, columns: context.state.orderedStatuses.map { status in
            let tasks = tasksByStatus[status.id] ?? []
            guard status.role == .done else {
                return BoardColumn(status: status, tasks: tasks.sorted {
                    ($0.createdAt, $0.key.number) < ($1.createdAt, $1.key.number)
                })
            }
            // A Task without a completion time (data from before it was recorded) counts as recent.
            let recent = tasks.filter { ($0.doneAt ?? .distantFuture) >= doneSince }
            return BoardColumn(
                status: status,
                tasks: recent.sorted {
                    ($0.doneAt ?? .distantFuture, $0.key.number) > ($1.doneAt ?? .distantFuture, $1.key.number)
                },
                olderTaskCount: tasks.count - recent.count
            )
        })
    }
}

public struct Board: Hashable, Codable, Sendable {
    /// How many days back the Done column reaches.
    public static let recentlyDoneDays = 7

    /// The current day in the user's time zone, for Deadline marks.
    public var today: Day
    public var columns: [BoardColumn]

    /// Whether `task` is overdue or due soon (see `DeadlineMark`); Tasks in the Done Status are never marked.
    public func deadlineMark(for task: Task) -> DeadlineMark? {
        let status = columns.first { $0.status.id == task.statusID }?.status
        return DeadlineMark.mark(deadline: task.deadline, today: today, isDone: status?.role == .done)
    }

    /// The earliest completion time the Done column still shows: the same time of day 7 days ago.
    static func recentlyDoneStart(now: Date, timeZone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(byAdding: .day, value: -recentlyDoneDays, to: now)
            ?? now.addingTimeInterval(-Double(recentlyDoneDays) * 24 * 60 * 60)
    }
}

public struct BoardColumn: Hashable, Codable, Sendable, Identifiable {
    public var status: Status
    /// The column's Tasks: oldest first, except in Done, where the most recently completed come first.
    public var tasks: [Task]
    /// Tasks in this Status that the board leaves out: in Done, those completed more than 7 days ago.
    public var olderTaskCount: Int

    public init(status: Status, tasks: [Task], olderTaskCount: Int = 0) {
        self.status = status
        self.tasks = tasks
        self.olderTaskCount = olderTaskCount
    }

    public var id: Status.ID { status.id }
}
