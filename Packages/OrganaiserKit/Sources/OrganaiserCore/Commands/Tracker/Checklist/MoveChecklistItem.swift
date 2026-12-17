import Foundation

/// Moves a Checklist item to another place in its Task's checklist.
public struct MoveChecklistItem: Command {
    public static let name = "move_checklist_item"
    public static let summary = """
        Move a Checklist item to another place in its Task's checklist. position is the item's new index: \
        0 is the top, the number of items minus 1 the bottom.
        """
    public static let argumentDescriptions = [
        "task": ChecklistItemArguments.task,
        "item": ChecklistItemArguments.item,
        "position": "The item's new index in the checklist, counted from 0 (the top)."
    ]

    public var task: String
    public var item: ChecklistItem.ID
    public var position: Int

    public init(task: String, item: ChecklistItem.ID, position: Int) {
        self.task = task
        self.item = item
        self.position = position
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Task {
        var (edited, index) = try context.state.checklistItem(item, ofTaskReferencedBy: task)
        let lastPosition = edited.checklistItems.count - 1
        guard (0...lastPosition).contains(position) else {
            throw .validation(
                field: "position",
                message: "The position must be between 0 and \(lastPosition) (0 is the top of the checklist)."
            )
        }
        let moved = edited.checklistItems.remove(at: index)
        edited.checklistItems.insert(moved, at: position)
        context.state.tasks[edited.id] = edited
        return edited
    }
}
