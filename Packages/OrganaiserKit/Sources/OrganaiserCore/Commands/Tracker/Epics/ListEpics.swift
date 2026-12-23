/// The epics with their milestones and progress, in the user's order.
public struct ListEpics: Query {
    public static let name = "list_epics"
    public static let summary = """
        List the epics of a Project, or of all Projects, in the user's order, each with its milestones and how many \
        of its Tasks are completed (canceled Tasks do not count; no progress means no Tasks yet; with isInPoints the \
        numbers are estimate points). list_tasks filters and groups by epic and milestone.
        """
    public static let argumentDescriptions = [
        "projectKey": "The Project key (any case) of a Project; omit for the epics of all Projects."
    ]

    public var projectKey: String?

    public init(projectKey: String? = nil) {
        self.projectKey = projectKey
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> [EpicDetails] {
        let projects = if let projectKey {
            [try context.state.requireProject(withKey: projectKey)]
        } else {
            context.state.orderedProjects
        }
        return context.state.details(of: projects.flatMap { context.state.epics(of: $0.id) })
    }
}

/// One epic with its milestones and progress.
public struct GetEpic: Query {
    public static let name = "get_epic"
    public static let summary = """
        Get one epic with its milestones in order and how many Tasks of the epic and of each milestone are completed \
        (canceled Tasks do not count; no progress means no Tasks yet; with isInPoints the numbers are estimate \
        points). list_tasks with a filter on the epic lists its Tasks.
        """
    public static let argumentDescriptions = [
        "epic": EpicArguments.epic,
        "projectKey": EpicArguments.projectKey
    ]

    public var epic: String
    public var projectKey: String?

    public init(epic: String, projectKey: String? = nil) {
        self.epic = epic
        self.projectKey = projectKey
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> EpicDetails {
        context.state.details(of: [try context.state.epic(epic, projectKey: projectKey)])[0]
    }
}
