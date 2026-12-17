import Foundation

/// Ticks or unticks a Checklist item.
public struct SetChecklistItemDone: Command {
    public static let name = "set_checklist_item_done"
    public static let summary = "Tick (isDone true) or untick (isDone false) a Checklist item of a Task."
    public static let argumentDescriptions = [
        "task": ChecklistItemArguments.task,
        "item": ChecklistItemArguments.item,
        "isDone": "true ticks the item, false unticks it."
    ]

    public var task: String
    public var item: ChecklistItem.ID
    public var isDone: Bool

    public init(task: String, item: ChecklistItem.ID, isDone: Bool) {
        self.task = task
        self.item = item
        self.isDone = isDone
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Task {
        var (edited, index) = try context.state.checklistItem(item, ofTaskReferencedBy: task)
        edited.checklistItems[index].isDone = isDone
        context.state.tasks[edited.id] = edited
        return edited
    }
}
