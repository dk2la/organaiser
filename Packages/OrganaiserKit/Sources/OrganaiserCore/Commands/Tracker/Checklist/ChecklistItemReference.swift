import Foundation

extension TrackerState {
    /// The Task `task` refers to and the index of its Checklist item `item`.
    func checklistItem(
        _ item: ChecklistItem.ID, ofTaskReferencedBy task: String
    ) throws(CommandError) -> (task: Task, index: Int) {
        let found = try self.task(referencedBy: task)
        guard let index = found.checklistItems.firstIndex(where: { $0.id == item }) else {
            throw .notFound("The Checklist item \(item.uuidString) of Task \(found.key)")
        }
        return (found, index)
    }
}

/// Argument help shared by the commands that change one Checklist item.
enum ChecklistItemArguments {
    static let task = "The Task key (e.g. T-3) or the Task id of the Task the Checklist item belongs to."
    static let item = "The Checklist item's id, as get_task returns it in task.checklist."
}
