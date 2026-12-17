import Foundation

/// Turns a Checklist item that grew big into its own Task: a new Task in Backlog, in the same Project
/// as the item's Task (with that Project's next Task key), titled like the item. The item is removed.
public struct PromoteChecklistItem: Command {
    public static let name = "promote_checklist_item"
    public static let summary = """
        Promote a Checklist item to its own Task: creates a Task in Backlog in the same Project as the item's Task \
        (with a new Task key), titled like the item, and removes the item from the checklist. Returns the new Task.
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
        guard let backlog = context.state.backlog else { throw .notFound("The Backlog Status") }
        let promotedItem = parent.checklistItems.remove(at: index)
        let prefix = parent.projectID.flatMap { context.state.projects[$0]?.key } ?? TaskKey.noProjectPrefix

        let promoted = Task(
            id: context.newID(),
            key: context.state.nextTaskKey(prefix: prefix),
            title: promotedItem.title,
            statusID: backlog.id,
            createdAt: context.now,
            projectID: parent.projectID
        )
        context.state.tasks[parent.id] = parent
        context.state.tasks[promoted.id] = promoted
        return promoted
    }
}
