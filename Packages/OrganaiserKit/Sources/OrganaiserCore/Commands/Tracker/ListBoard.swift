import Foundation

/// The board. For one Project, or only untriaged Tasks (without a Project), it has one column per Status of
/// that set; for all Tasks one per Status category, because each Project has its own Statuses.
/// Completed and Canceled columns show only Tasks closed in the last `Board.recentlyClosedDays` days.
public struct ListBoard: Query {
    public static let name = "list_board"
    public static let summary = """
        List the board: columns with their Tasks, oldest first. For one Project, or for untriaged Tasks only, \
        there is a column for every Status in order. For all Tasks there is one for every Status category, \
        because each Project has its own Statuses; the statuses of the result tell the Status of each Task. \
        (While there are no Projects, all Tasks share one set and the columns are its Statuses.) \
        Completed and Canceled columns show only Tasks closed in the last 7 days.
        """
    public static let argumentDescriptions = [
        "projectKey": "Show only the Tasks of the Project with this Project key (any case), e.g. ORG.",
        "untriaged": "true shows only untriaged Tasks (those without a Project)."
    ]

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
        let state = context.state
        let projectID = try state.statusSet(ofProjectWithKey: projectKey)
        let showsAll = !showsUntriaged && projectID == nil
        let isOneSet = !showsAll || state.orderedProjects.isEmpty
        let shown = state.tasks.values.filter { task in
            !task.isInTrash && (showsAll || task.projectID == projectID)
        }
        let closedSince = Board.recentlyClosedStart(now: context.now, timeZone: context.timeZone)
        let columns: [BoardColumn]
        if isOneSet {
            let tasks = Dictionary(grouping: shown) { state.status(of: $0)?.id }
            columns = state.statuses(of: projectID).map { status in
                BoardColumn(status: status, allTasks: tasks[status.id] ?? [], closedSince: closedSince)
            }
        } else {
            let tasks = Dictionary(grouping: shown) { state.status(of: $0)?.category }
            columns = StatusCategory.allCases.map { category in
                BoardColumn(category: category, allTasks: tasks[category] ?? [], closedSince: closedSince)
            }
        }
        let sets: [Project.ID?] = isOneSet ? [projectID] : [nil] + state.orderedProjects.map(\.id)
        return Board(
            today: Day(containing: context.now, in: context.timeZone), columns: columns,
            statuses: sets.flatMap(state.statuses(of:)))
    }
}

public struct Board: Hashable, Codable, Sendable {
    /// How many days back Completed and Canceled columns reach.
    public static let recentlyClosedDays = 7

    /// The current day in the user's time zone, for Deadline marks.
    public var today: Day
    public var columns: [BoardColumn]
    /// The Statuses of every set the board shows Tasks of, each set in board order.
    public var statuses: [Status]

    /// The column new Tasks land in: the first Backlog one.
    public var newTaskColumnID: BoardColumn.ID? {
        columns.first { $0.category == .backlog }?.id
    }

    public func status(of task: Task) -> Status? {
        statuses.first { $0.id == task.statusID }
    }

    /// The Statuses `task` can move to: those of its own set.
    public func statuses(for task: Task) -> [Status] {
        statuses.filter { $0.projectID == task.projectID }
    }

    /// Whether `task` is overdue or its Deadline is soon (see `DeadlineMark`); closed Tasks
    /// are never marked.
    public func deadlineMark(for task: Task) -> DeadlineMark? {
        let isClosed = status(of: task)?.category.isClosed ?? false
        return DeadlineMark.mark(deadline: task.deadline, today: today, isClosed: isClosed)
    }

    /// The earliest closing time those columns still show: the same time of day 7 days ago.
    static func recentlyClosedStart(now: Date, timeZone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(byAdding: .day, value: -recentlyClosedDays, to: now)
            ?? now.addingTimeInterval(-Double(recentlyClosedDays) * 24 * 60 * 60)
    }
}

/// One column of the board: a Status or, on a board of several Projects, a Status category.
public struct BoardColumn: Hashable, Codable, Sendable, Identifiable {
    /// The Status the column stands for; nil when it stands for a whole category.
    public var status: Status?
    public var category: StatusCategory
    /// The column's Tasks: oldest first, except in Completed and Canceled, where the most recently closed come first.
    public var tasks: [Task]
    /// Tasks in this column that the board leaves out: in Completed and Canceled, those closed more than 7 days ago.
    public var olderTaskCount: Int

    public init(status: Status, tasks: [Task], olderTaskCount: Int = 0) {
        self.init(status: status, category: status.category, tasks: tasks, olderTaskCount: olderTaskCount)
    }

    public init(category: StatusCategory, tasks: [Task], olderTaskCount: Int = 0) {
        self.init(status: nil, category: category, tasks: tasks, olderTaskCount: olderTaskCount)
    }

    private init(status: Status?, category: StatusCategory, tasks: [Task], olderTaskCount: Int) {
        self.status = status
        self.category = category
        self.tasks = tasks
        self.olderTaskCount = olderTaskCount
    }

    public var id: String { status?.id.uuidString ?? category.rawValue }

    /// The name of the Status or of the category.
    public var name: String { status?.name ?? category.name }
}

private extension BoardColumn {
    /// The column with `allTasks` in order, without those closed before `closedSince`.
    init(status: Status, allTasks: [Task], closedSince: Date) {
        self.init(status: status, tasks: allTasks)
        arrange(closedSince: closedSince)
    }

    init(category: StatusCategory, allTasks: [Task], closedSince: Date) {
        self.init(category: category, tasks: allTasks)
        arrange(closedSince: closedSince)
    }

    private mutating func arrange(closedSince: Date) {
        guard category.isClosed else {
            tasks.sort {
                ($0.createdAt, $0.key.number, $0.key.prefix) < ($1.createdAt, $1.key.number, $1.key.prefix)
            }
            return
        }
        // A Task without a closing time (data from before it was recorded) counts as recent.
        let recent = tasks.filter { ($0.closedAt ?? .distantFuture) >= closedSince }
        olderTaskCount = tasks.count - recent.count
        tasks = recent.sorted {
            ($0.closedAt ?? .distantFuture, $0.key.number, $0.key.prefix)
                > ($1.closedAt ?? .distantFuture, $1.key.number, $1.key.prefix)
        }
    }
}
