/// One Project with its Tasks and Notes, for the Project screen.
public struct GetProject: Query {
    public static let name = "get_project"
    public static let summary = """
        Get one Project with its Tasks in board order (by Status, then in Manual order), its Statuses, and its Notes \
        (most recently changed first).
        """
    public static let argumentDescriptions = ["projectKey": "The Project key (any case), e.g. ORG."]

    /// The Project key (any case).
    public var projectKey: String

    public init(projectKey: String) {
        self.projectKey = projectKey
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> ProjectDetails {
        let project = try context.state.requireProject(withKey: projectKey)
        let statuses = context.state.shownStatuses(of: project.id)
        let sprints = context.sprints()
        let position = Dictionary(uniqueKeysWithValues: statuses.enumerated().map { ($1.id, $0) })
        let tasks = context.state.tasks.values
            .filter { $0.projectID == project.id && !$0.isInTrash }
            .map { ($0, position[$0.statusID] ?? .max, ManualOrder(of: $0)) }
            .sorted { ($0.1, $0.2) < ($1.1, $1.2) }
            .map { context.state.withVisibleReferences($0.0, sprints: sprints) }
        let notes = context.state.notes.values
            .filter { $0.projectID == project.id && !$0.isInTrash }
            .sorted(by: Note.mostRecentlyChangedFirst)
        return ProjectDetails(project: project, tasks: tasks, statuses: statuses, notes: notes)
    }
}

/// A Project and what belongs to it.
public struct ProjectDetails: Hashable, Codable, Sendable {
    public var project: Project
    /// The Project's Tasks in board order: by Status, then in Manual order.
    public var tasks: [Task]
    /// The Project's Statuses in board order, with Duplicate while a Task is in it.
    public var statuses: [Status]
    /// The Project's Notes, most recently changed first.
    public var notes: [Note]

    /// The Status of `task`, if it still exists.
    public func status(of task: Task) -> Status? {
        statuses.first { $0.id == task.statusID }
    }
}
