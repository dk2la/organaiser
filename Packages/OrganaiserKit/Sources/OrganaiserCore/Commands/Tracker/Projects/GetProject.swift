/// One Project with its Tasks and Notes, for the Project screen.
public struct GetProject: Query {
    public static let name = "get_project"
    public static let summary = """
        Get one Project with its Tasks in board order (by Status, then oldest first), all Statuses, and its Notes \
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
        let statuses = context.state.orderedStatuses
        let position = Dictionary(uniqueKeysWithValues: statuses.enumerated().map { ($1.id, $0) })
        let tasks = context.state.tasks.values
            .filter { $0.projectID == project.id && !$0.isInTrash }
            .sorted {
                (position[$0.statusID] ?? .max, $0.createdAt, $0.key.number)
                    < (position[$1.statusID] ?? .max, $1.createdAt, $1.key.number)
            }
        let notes = context.state.notes.values
            .filter { $0.projectID == project.id && !$0.isInTrash }
            .sorted(by: Note.mostRecentlyChangedFirst)
        return ProjectDetails(project: project, tasks: tasks, statuses: statuses, notes: notes)
    }
}

/// A Project and what belongs to it.
public struct ProjectDetails: Hashable, Codable, Sendable {
    public var project: Project
    /// The Project's Tasks in board order: by Status, then oldest first.
    public var tasks: [Task]
    /// All Statuses in board order, to show each Task's Status.
    public var statuses: [Status]
    /// The Project's Notes, most recently changed first.
    public var notes: [Note]

    /// The Status of `task`, if it still exists.
    public func status(of task: Task) -> Status? {
        statuses.first { $0.id == task.statusID }
    }
}
