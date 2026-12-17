import Foundation

/// Removes a Checklist item from its Task.
public struct RemoveChecklistItem: Command {
    public static let name = "remove_checklist_item"
    public static let summary = "Remove a Checklist item from a Task. It can be brought back by undoing the change."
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
        var (edited, index) = try context.state.checklistItem(item, ofTaskReferencedBy: task)
        edited.checklistItems.remove(at: index)
        context.state.tasks[edited.id] = edited
        return edited
    }
}
