/// The Tasks planned for each day from a given day on (today by default), earliest day first.
/// Tasks in the Done-role Status are left out: there is nothing left to plan for them.
public struct ListPlannedTasks: Query {
    public static let name = "list_planned_tasks"
    public static let summary = """
        List the Tasks that have a Planned date, grouped by day, from today (or the given day) on. \
        Tasks already in the Done Status are left out.
        """
    public static let argumentDescriptions = [
        "from": "The first day to list, as YYYY-MM-DD; omit it to start from today."
    ]

    public var from: Day?

    public init(from: Day? = nil) {
        self.from = from
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> [PlannedDay] {
        let start = from ?? Day(containing: context.now, in: context.timeZone)
        let doneIDs = Set(context.state.statuses.values.filter { $0.role == .done }.map(\.id))
        let planned = context.state.tasks.values.filter { task in
            guard let day = task.plannedDate, !task.isInTrash else { return false }
            return day >= start && !doneIDs.contains(task.statusID)
        }
        // Every Task in `planned` has a Planned date (filtered above).
        let byDay = Dictionary(grouping: planned) { $0.plannedDate ?? start }
        return byDay.keys.sorted().map { day in
            PlannedDay(day: day, tasks: (byDay[day] ?? []).sorted {
                ($0.createdAt, $0.key.number) < ($1.createdAt, $1.key.number)
            })
        }
    }
}

/// One day and the Tasks planned for it, oldest first.
public struct PlannedDay: Hashable, Codable, Sendable {
    public var day: Day
    public var tasks: [Task]

    public init(day: Day, tasks: [Task]) {
        self.day = day
        self.tasks = tasks
    }
}
