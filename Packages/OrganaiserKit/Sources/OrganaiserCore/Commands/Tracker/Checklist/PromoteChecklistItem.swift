import Foundation

/// Turns a Checklist item that grew big into a subtask of its Task: a new Task in Backlog, titled like the item. The
/// item is removed.
public struct PromoteChecklistItem: Command {
    public static let name = "promote_checklist_item"
    public static let summary = """
        Promote a Checklist item to a subtask of its Task: creates a Task in Backlog with the Project, the priority \
        and the epic of the item's Task, titled like the item, and removes the item from the checklist. Returns the \
        new Task.
        """
    public static let argumentDescriptions = [
        "task": ChecklistItemArguments.task,
        "item": ChecklistItemArguments.item
    ]

    public var task: String
    public var item: ChecklistItem.ID

    public init(task: String, item: ChecklistItem.ID) {
        self.task = task
        self.item = item
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Task {
        var parent: Task
        let index: Int
        (parent, index) = try context.state.checklistItem(item, ofTaskReferencedBy: task)
        let promotedItem = parent.checklistItems.remove(at: index)
        context.state.tasks[parent.id] = parent
        return try context.createTask(
            title: promotedItem.title, status: nil, note: nil, properties: TaskFields(), parent: parent)
    }
}
