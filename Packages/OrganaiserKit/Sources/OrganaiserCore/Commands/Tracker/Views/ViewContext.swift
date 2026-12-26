import Foundation

/// What the properties of a Task are read from while a view query runs.
struct ViewContext {
    let state: TrackerState
    let now: Date
    let timeZone: TimeZone
    let firstWeekday: Int
    let today: Day
    let sprints: SprintIndex
    private let derived: DerivedData
    /// Whether it is there to name what a stored view refers to.
    let isForNames: Bool
    /// The sets of Statuses that Tasks of the view can be from: Projects, and nil for Tasks without one.
    private(set) var sets: [Project.ID?]
    /// The Projects among `sets`.
    private(set) var projects: [Project]
    /// The Statuses of `sets`, each set in board order.
    private(set) var statuses: [Status]

    /// `includingTrash` also takes the Projects in Trash, to name what a stored view refers to.
    init(_ context: CommandContext, includingTrash: Bool = false) {
        state = context.state
        derived = context.derived ?? DerivedData()
        sprints = context.state.sprints(at: context.now, known: context.sprintIndex)
        isForNames = includingTrash
        now = context.now
        timeZone = context.timeZone
        firstWeekday = context.firstWeekday
        today = Day(containing: context.now, in: context.timeZone)
        let trashed = includingTrash ? context.state.projects.values.filter(\.isInTrash) : []
        projects = context.state.orderedProjects + trashed.sorted { $0.name < $1.name }
        sets = [nil] + projects.map(\.id)
        statuses = sets.flatMap(context.state.shownStatuses(of:))
    }

    var tree: TaskTree { derived.tree(of: state) }
    var relationRoles: RelationRoles { derived.relationRoles(in: state) }
    var linkStates: [Task.ID: Set<GitHubLink.State>] { derived.linkStates(in: state) }
    var agentNames: [String] { derived.agentNames(in: state) }
    /// The sprints that Tasks are in now.
    var usedSprints: Set<Sprint.ID> { derived.usedSprints(in: state, at: now) }

    /// The labels that Tasks of `sets` can have, by name.
    var labels: [TaskLabel] { state.labels(ofProjects: Set(projects.map(\.id))) }

    /// The epics of `projects`, each Project's in the user's order.
    var epics: [Epic] { projects.flatMap { state.epics(of: $0.id) } }

    /// Leaves only the sets that Tasks passing `filter` can be from: it can ask for Projects, or for something that
    /// belongs to one, such as an epic.
    mutating func narrow(to filter: FilterMatcher) {
        sets = sets.filter { filter.canMatch([.project: $0.map { [$0.uuidString] } ?? []]) }
        projects = projects.filter { sets.contains($0.id) }
        statuses = statuses.filter { sets.contains($0.projectID) }
    }

    /// The name of the Project whose set of Statuses it is.
    func nameOfSet(_ project: Project.ID?) -> String {
        project.map { state.projects[$0]?.name ?? "" } ?? "No Project"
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
