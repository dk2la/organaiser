import Foundation

/// Moves a Task into another Project, or out of its Project. The Task gets the next Task key of its
/// new Project (or the shared `T` counter) and keeps every earlier key as an alias.
/// Its Status becomes its counterpart in the new Project's set.
public struct MoveTaskToProject: Command {
    public static let name = "move_task_to_project"
    public static let summary = """
        Move a Task into another Project, or out of any Project (omit projectKey). The Task gets a new Task key \
        from its new Project's counter (e.g. ORG-3 becomes WORK-7); its old keys stay valid as aliases. \
        Each Project has its own Statuses: the Task takes the Status with the same name and category there, \
        otherwise the first one of the category.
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
        var task = try context.state.task(referencedBy: self.task)
        let project = try projectKey.map { key throws(CommandError) in try context.state.requireProject(withKey: key) }
        guard task.projectID != project?.id else { return task }

        if let status = context.state.status(of: task),
           let counterpart = context.state.statuses(of: project?.id).counterpart(of: status) {
            task.enter(counterpart, at: context.now)
        }
        task.projectID = project?.id
        task.rekey(to: context.state.nextTaskKey(prefix: project?.key ?? TaskKey.noProjectPrefix))
        context.state.tasks[task.id] = task
        return task
    }
}
