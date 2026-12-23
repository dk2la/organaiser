import Foundation

/// What the properties of a Task are read from while a view query runs.
struct ViewContext {
    let state: TrackerState
    let now: Date
    let timeZone: TimeZone
    let firstWeekday: Int
    let today: Day
    /// The sets of Statuses that Tasks of the view can be from: Projects, and nil for Tasks without one.
    private(set) var sets: [Project.ID?]
    /// The Projects among `sets`.
    private(set) var projects: [Project]
    /// The Statuses of `sets`, each set in board order.
    private(set) var statuses: [Status]

    init(_ context: CommandContext) {
        state = context.state
        now = context.now
        timeZone = context.timeZone
        firstWeekday = context.firstWeekday
        today = Day(containing: context.now, in: context.timeZone)
        projects = context.state.orderedProjects
        sets = [nil] + projects.map(\.id)
        statuses = sets.flatMap(context.state.statuses(of:))
    }

    /// Leaves only the sets that Tasks passing `filter` can be from.
    mutating func narrow(to filter: FilterMatcher) {
        sets = sets.filter { filter.canMatch([.project: $0.map { [$0.uuidString] } ?? []]) }
        projects = projects.filter { sets.contains($0.id) }
        statuses = statuses.filter { sets.contains($0.projectID) }
    }

    func day(of date: Date) -> Day { Day(containing: date, in: timeZone) }

    func project(of task: Task) -> Project? { task.projectID.flatMap { state.projects[$0] } }

    /// The earliest closing time that shows; nil shows none.
    func closedSince(_ closed: ClosedTasks) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return switch closed {
        case .day: calendar.date(byAdding: .day, value: -1, to: now)
        case .week: calendar.date(byAdding: .day, value: -ClosedTasks.daysInWeek, to: now)
        case .month: calendar.date(byAdding: .month, value: -1, to: now)
        case .all: .distantPast
        case .hidden: nil
        }
    }
}
