/// The labels to mark Tasks with, by name.
public struct ListLabels: Query {
    public static let name = "list_labels"
    public static let summary = """
        List the labels with their ids, names and colors, by name. A label is shared by all Tasks (no projectID) or \
        belongs to one Project and is only for its Tasks. Put labels on Tasks with create_tasks or update_tasks; \
        list_tasks filters and groups by them.
        """
    public static let argumentDescriptions = [
        "projectKey": """
            The Project key (any case) of a Project: lists the labels its Tasks can have, its own and the shared \
            ones. Omit for the labels of all Projects.
            """
    ]

    /// Only what Tasks of this Project can have; nil for all labels but those of Projects in Trash.
    public var projectKey: String?

    public init(projectKey: String? = nil) {
        self.projectKey = projectKey
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> [TaskLabel] {
        guard let projectKey else {
            return context.state.labels(ofProjects: Set(context.state.orderedProjects.map(\.id)))
        }
        return context.state.labels(forTasksIn: try context.state.requireProject(withKey: projectKey).id)
    }
}
