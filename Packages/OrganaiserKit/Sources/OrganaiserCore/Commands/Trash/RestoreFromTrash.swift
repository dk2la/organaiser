import Foundation

/// Takes an item out of Trash. Restoring a Task brings back the subtasks that went to Trash with it, restoring a
/// Project brings back the Tasks and Notes that went to Trash with it.
public struct RestoreFromTrash: Command {
    public static let name = "restore_from_trash"
    public static let summary = """
        Restore a Task, Note or Project from Trash. Restoring a Task also restores the subtasks that went to Trash \
        with it, not those deleted before. Restoring a Project also restores the Tasks and Notes that \
        went to Trash with it. A Task or Note whose Project is in Trash cannot be restored on its own: restore \
        the Project.
        """
    public static let argumentDescriptions = ["item": "The id of the item in Trash, as list_trash returns it."]

    /// The id of the Task, Note or Project in Trash.
    public var item: UUID

    public init(item: UUID) {
        self.item = item
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> TrashEntry {
        let entry = try context.state.requireTrashEntry(item)
        switch entry.kind {
        case .task:
            guard var task = context.state.tasks[item] else { break }
            try Self.requireProjectNotInTrash(task.projectID, of: entry, in: context.state)
            for subtask in context.state.tasksInTrash(with: item) { Self.restore(subtask, in: &context.state) }
            task.takeOutOfTrash()
            context.state.tasks[task.id] = task
        case .note:
            guard var note = context.state.notes[item] else { break }
            try Self.requireProjectNotInTrash(note.projectID, of: entry, in: context.state)
            note.deletedAt = nil
            note.deletedWithProject = nil
            context.state.notes[note.id] = note
        case .project:
            Self.restoreProject(item, in: &context.state)
        }
        return entry
    }

    private static func restoreProject(_ id: Project.ID, in state: inout TrackerState) {
        guard var project = state.projects[id] else { return }
        for var task in state.tasks.values where task.projectID == id && state.wentToTrashWithProject(task) {
            task.takeOutOfTrash()
            state.tasks[task.id] = task
        }
        for var note in state.notes.values where note.projectID == id && state.wentToTrashWithProject(note) {
            note.deletedAt = nil
            note.deletedWithProject = nil
            state.notes[note.id] = note
        }
        project.deletedAt = nil
        state.projects[id] = project
    }

    /// Restores a subtask with its parent. When its own Project went to Trash meanwhile, it comes back with that.
    private static func restore(_ subtask: Task, in state: inout TrackerState) {
        if state.trashedProject(subtask.projectID) == nil {
            state.tasks[subtask.id]?.takeOutOfTrash()
        } else {
            state.tasks[subtask.id]?.deletedWithTask = nil
            state.tasks[subtask.id]?.deletedWithProject = true
        }
    }

    private static func requireProjectNotInTrash(
        _ projectID: Project.ID?, of entry: TrashEntry, in state: TrackerState
    ) throws(CommandError) {
        guard let project = state.trashedProject(projectID) else { return }
        throw .validation(
            field: "item",
            message: "\(entry.readableName) cannot be restored on its own: its Project \(project.key) is in Trash. "
                + "Restore the Project instead.")
    }
}

private extension Task {
    mutating func takeOutOfTrash() {
        deletedAt = nil
        deletedWithProject = nil
        deletedWithTask = nil
    }
}
