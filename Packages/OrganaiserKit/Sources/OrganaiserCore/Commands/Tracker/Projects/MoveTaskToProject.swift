import Foundation

/// Moves a Task into another Project, or out of its Project. The Task gets the next Task key of its
/// new Project (or the shared `T` counter) and keeps every earlier key as an alias.
/// Its Status becomes its counterpart in the new Project's set. Its subtasks from the same Project move along.
public struct MoveTaskToProject: Command {
    public static let name = "move_task_to_project"
    public static let summary = """
        Move a Task into another Project, or out of any Project (omit projectKey). The Task gets a new Task key \
        from its new Project's counter (e.g. ORG-3 becomes WORK-7); its old keys stay valid as aliases. \
        Each Project has its own Statuses: the Task takes the Status with the same name and category there, \
        otherwise the first one of the category. Labels of its old Project are swapped for labels with the same \
        name (of the new Project, or shared), or removed when there are none. It leaves its epic, milestone and \
        sprint. \
        It keeps the points of its estimate, which show if the new Project uses estimates. \
        Its subtasks from the same Project move along in the same way, at every depth.
        """
    public static let argumentDescriptions = [
        "task": "The Task: its Task key (or any earlier key), e.g. ORG-3, or its id.",
        "projectKey": "The Project key to move the Task to (any case); omit to take it out of its Project."
    ]

    /// The Task: its Task key, an alias or its id.
    public var task: String
    /// The Project key of the target Project (any case); nil takes the Task out of its Project.
    public var projectKey: String?

    public init(task: String, projectKey: String?) {
        self.task = task
        self.projectKey = projectKey
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Task {
        try context.updateTask(
            task, fields: TaskFields(projectKey: projectKey), clearing: projectKey == nil ? [.projectKey] : [])
    }
}
