/// Moves several Tasks to Trash as one change, each the way `DeleteTask` does.
public struct DeleteTasks: Command {
    public static let name = "delete_tasks"
    public static let summary = """
        Delete several Tasks in one step: move them to Trash with their subtasks at every depth, where they can be \
        restored (restore_from_trash) or deleted permanently. If one Task does not exist nothing changes. The whole \
        call is one Activity log entry, undone together.
        """
    public static let argumentDescriptions = [
        "tasks": "The Task keys (e.g. T-3) or Task ids; at least one."
    ]

    public var tasks: [String]

    public init(_ tasks: [String]) {
        self.tasks = tasks
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> [Task] {
        guard !tasks.isEmpty else {
            throw .validation(field: "tasks", message: "Give at least one Task to delete.")
        }
        var chosen: [Task.ID] = []
        for (index, reference) in tasks.enumerated() {
            do throws(CommandError) {
                chosen.append(try context.state.task(referencedBy: reference).id)
            } catch {
                throw .item(path: "tasks[\(index)]", name: reference, error: error)
            }
        }
        // A subtask goes with its parent when both are chosen, and comes back with it.
        let tree = TaskTree(context.state)
        let goneWithParent = Set(chosen.flatMap { tree.allSubtasks(of: $0) })
        for id in Set(chosen) where !goneWithParent.contains(id) {
            _ = try DeleteTask(task: id.uuidString).execute(in: &context)
        }
        return chosen.compactMap { context.state.tasks[$0] }
    }
}
