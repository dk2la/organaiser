/// Changes how a Project works. Each setting that is given is set; the others stay as they are.
public struct SetProjectSettings: Command {
    public static let name = "set_project_settings"
    public static let summary = """
        Change the settings of a Project; those left out stay as they are. list_projects returns them. They are about \
        Tasks with subtasks, and both are off in a new Project. What closes by itself is part of the change that \
        caused it, and undone with it. Reopening a Task reopens nothing else.
        """
    public static let argumentDescriptions = [
        "projectKey": "The Project key (any case), e.g. ORG.",
        "closesParents": """
            Whether a Task of the Project closes with its last open subtask: it is completed when at least one subtask \
            was completed, otherwise canceled.
            """,
        "closesSubtasks": """
            Whether an open subtask of the Project closes with its parent, completed or canceled like it.
            """
    ]

    /// The Project key (any case).
    public var projectKey: String
    public var closesParents: Bool?
    public var closesSubtasks: Bool?

    public init(projectKey: String, closesParents: Bool? = nil, closesSubtasks: Bool? = nil) {
        self.projectKey = projectKey
        self.closesParents = closesParents
        self.closesSubtasks = closesSubtasks
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Project {
        var project = try context.state.requireProject(withKey: projectKey)
        project.closesParents = closesParents ?? project.closesParents
        project.closesSubtasks = closesSubtasks ?? project.closesSubtasks
        context.state.projects[project.id] = project
        return project
    }
}
