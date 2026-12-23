import Foundation

/// Moves a Task to another Status (a board column). Moving it into the category Completed or Canceled records
/// the time (`Task.doneAt`, `Task.canceledAt`); moving it out clears that. The Task goes to the top of its new
/// Status; `ReorderTasks` moves it to a given place there. Its parent and its subtasks can close with it (see
/// `Project.closesParents`).
public struct MoveTask: Command {
    public static let name = "move_task"
    public static let summary = """
        Move a Task to another Status (a board column). Its Status category says what that means: Completed \
        finishes the Task and Canceled drops it without finishing it (both record when), any other reopens it. \
        Give either a Status or a Status category. Each Project has its own Statuses: get their ids and categories \
        from list_statuses with the projectKey of the Task's Project (without one for a Task without a Project). \
        The Task goes to the top of its new Status in the Manual order; to choose its place use reorder_tasks.
        """
    public static let argumentDescriptions = [
        "task": "The Task key (e.g. T-3) or the Task id.",
        "statusID": "The id of the Status to move the Task to: one of its Project's, as list_statuses returns it.",
        "category": """
            Instead of statusID: moves the Task to the first Status of this category in its own Project. \
            A Task that already is in the category stays where it is.
            """
    ]

    /// The Task key (e.g. "T-3") or the Task id.
    public var task: String
    public var statusID: Status.ID?
    /// Instead of `statusID`: the first Status of this category in the Task's set.
    public var category: StatusCategory?

    public init(task: String, statusID: Status.ID) {
        self.task = task
        self.statusID = statusID
    }

    public init(task: String, category: StatusCategory) {
        self.task = task
        self.category = category
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Task {
        var task = try context.state.task(referencedBy: task)
        let status = task.statusID
        let wasOpen = context.state.isOpen(task.id)
        try context.move(&task, to: try choice())
        guard task.statusID != status else { return task }
        context.state.tasks[task.id] = task
        if wasOpen { context.closeRelatives(of: [task.id], keeping: [task.id]) }
        context.state.placeAtTopOfGroup([task.id], now: context.now)
        return context.state.tasks[task.id] ?? task
    }

    private func choice() throws(CommandError) -> StatusChoice {
        switch (statusID, category) {
        case (let statusID?, nil): return .id(statusID)
        case (nil, let category?): return .category(category)
        default:
            throw .validation(field: "statusID", message: "Give either a statusID or a category, and not both.")
        }
    }
}
