import Foundation

/// Changes the text of a Checklist item.
public struct EditChecklistItem: Command {
    public static let name = "edit_checklist_item"
    public static let summary = "Change the text of a Checklist item of a Task."
    public static let argumentDescriptions = [
        "task": ChecklistItemArguments.task,
        "item": ChecklistItemArguments.item,
        "title": "The new text; must not be empty."
    ]

    public var task: String
    public var item: ChecklistItem.ID
    public var title: String

    public init(task: String, item: ChecklistItem.ID, title: String) {
        self.task = task
        self.item = item
        self.title = title
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Task {
        var (edited, index) = try context.state.checklistItem(item, ofTaskReferencedBy: task)
        edited.checklistItems[index].title = try ChecklistItem.validTitle(title)
        context.state.tasks[edited.id] = edited
        return edited
    }
}
