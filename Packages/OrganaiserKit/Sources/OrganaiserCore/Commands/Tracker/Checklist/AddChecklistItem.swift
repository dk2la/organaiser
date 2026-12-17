/// Adds a Checklist item at the end of a Task's checklist, unticked.
public struct AddChecklistItem: Command {
    public static let name = "add_checklist_item"
    public static let summary = """
        Add a Checklist item (a small step with no Status and no Task key) at the end of a Task's checklist. \
        Returns the Task with its checklist; the new item is the last one.
        """
    public static let argumentDescriptions = [
        "task": "The Task key (e.g. T-3) or the Task id.",
        "title": "The Checklist item's text; must not be empty."
    ]

    public var task: String
    public var title: String

    public init(task: String, title: String) {
        self.task = task
        self.title = title
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Task {
        var edited = try context.state.task(referencedBy: task)
        let title = try ChecklistItem.validTitle(title)
        edited.checklistItems.append(ChecklistItem(id: context.newID(), title: title))
        context.state.tasks[edited.id] = edited
        return edited
    }
}
