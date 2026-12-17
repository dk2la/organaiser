/// Gives a Project a new name. Its Project key and its Tasks' keys stay the same.
public struct RenameProject: Command {
    public static let name = "rename_project"
    public static let summary = "Rename a Project. Its Project key and its Tasks' keys stay the same."
    public static let argumentDescriptions = [
        "projectKey": "The Project key of the Project to rename (any case), e.g. ORG.",
        "name": "The Project's new name."
    ]

    /// The Project key of the Project to rename (any case).
    public var projectKey: String
    public var name: String

    public init(projectKey: String, name: String) {
        self.projectKey = projectKey
        self.name = name
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Project {
        var project = try context.state.requireProject(withKey: projectKey)
        project.name = try Project.validName(name)
        context.state.projects[project.id] = project
        return project
    }
}

extension TrackerState {
    /// The Project with this Project key (any case), or `notFound`; `inTrash` for a Project in Trash.
    func requireProject(withKey key: String) throws(CommandError) -> Project {
        guard let found = project(withKey: key) else {
            throw .notFound("Project \(key.trimmingCharacters(in: .whitespacesAndNewlines).uppercased())")
        }
        if found.isInTrash { throw .inTrash("Project \(found.key) “\(found.name)”") }
        return found
    }
}
