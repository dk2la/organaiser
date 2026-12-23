/// Moves a Project to Trash together with its Tasks and Notes. Restoring the Project brings them back.
/// The Project keeps its Project key while in Trash.
public struct DeleteProject: Command {
    public static let name = "delete_project"
    public static let summary = """
        Delete a Project: move it to Trash together with all its Tasks and Notes. Restoring the Project \
        (restore_from_trash) brings them back. Its Project key stays taken until it is deleted permanently.
        """
    public static let argumentDescriptions = ["projectKey": "The Project key (any case), e.g. ORG."]

    public var projectKey: String

    public init(projectKey: String) {
        self.projectKey = projectKey
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Project {
        var project = try context.state.requireProject(withKey: projectKey)
        project.deletedAt = context.now
        context.state.projects[project.id] = project
        for var task in context.state.tasks.values where task.projectID == project.id && !task.isInTrash {
            task.deletedAt = context.now
            task.deletedWithProject = true
            task.deletedWithTask = nil
            context.state.tasks[task.id] = task
        }
        for var note in context.state.notes.values where note.projectID == project.id && !note.isInTrash {
            note.deletedAt = context.now
            note.deletedWithProject = true
            context.state.notes[note.id] = note
        }
        return project
    }
}
