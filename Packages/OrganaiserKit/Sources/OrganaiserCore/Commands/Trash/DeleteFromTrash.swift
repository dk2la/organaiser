import Foundation

/// Deletes an item in Trash permanently, a Task with the subtasks that went to Trash with it. Deleting a
/// Project permanently also deletes its Tasks and Notes. Task keys of deleted Tasks are still never reused.
public struct DeleteFromTrash: Command {
    public static let name = "delete_from_trash"
    public static let summary = """
        Permanently delete a Task, Note or Project that is in Trash. A Task takes the subtasks that went to Trash with \
        it along, and a Project its Tasks and Notes. \
        Only items already in Trash can be deleted permanently; use delete_task, delete_note or delete_project first.
        """
    public static let argumentDescriptions = ["item": "The id of the item in Trash, as list_trash returns it."]

    /// The id of the Task, Note or Project in Trash.
    public var item: UUID

    public init(item: UUID) {
        self.item = item
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> TrashEntry {
        let entry = try context.state.requireTrashEntry(item)
        context.state.deletePermanently(entry)
        return entry
    }
}

/// Permanently deletes everything in Trash.
public struct EmptyTrash: Command {
    public static let name = "empty_trash"
    public static let summary = """
        Permanently delete everything in Trash (Tasks, Notes, Projects with their Tasks and Notes). \
        Returns how many Trash entries were deleted.
        """

    public init() {}

    public func execute(in context: inout CommandContext) throws(CommandError) -> Int {
        let entries = context.state.trashEntries
        for entry in entries { context.state.deletePermanently(entry) }
        // A Project took a Task of its own that had taken subtasks of other Projects along: they are listed now.
        for entry in context.state.trashEntries { context.state.deletePermanently(entry) }
        return entries.count
    }
}

extension TrackerState {
    /// Removes the item for good: a Task with its Comments, its Relations and the subtasks that went to Trash with it;
    /// a Project with all its Tasks, Notes, Statuses, labels, epics, sprints and repositories.
    mutating func deletePermanently(_ entry: TrashEntry) {
        switch entry.kind {
        case .task:
            let deleted = Set(tasksInTrash(with: entry.id).map(\.id) + [entry.id])
            for id in deleted { tasks[id] = nil }
            removeRecords(about: deleted)
        case .note: notes[entry.id] = nil
        case .project:
            let deleted = Set(tasks.values.filter { $0.projectID == entry.id }.map(\.id))
            removeRecords(about: deleted)
            // Of a Task deleted on its own it stays, so that the issue does not become a Task again.
            gitHubIssues = gitHubIssues.filter { !deleted.contains($0.value.taskID) }
            tasks = tasks.filter { $0.value.projectID != entry.id }
            notes = notes.filter { $0.value.projectID != entry.id }
            statuses = statuses.filter { $0.value.projectID != entry.id }
            labels = labels.filter { $0.value.projectID != entry.id }
            for epic in epics(of: entry.id) {
                epics[epic.id] = nil
                milestones = milestones.filter { $0.value.epicID != epic.id }
            }
            repositories = repositories.filter { $0.value.projectID != entry.id }
            statusRules = statusRules.filter { $0.value.projectID != entry.id }
            sprintPlans = sprintPlans.filter { $0.value.projectID != entry.id }
            sprintResults = sprintResults.filter { $0.value.projectID != entry.id }
            projects[entry.id] = nil
        }
    }

    /// Removes the Comments on these Tasks, their Relations and their links.
    private mutating func removeRecords(about deleted: Set<Task.ID>) {
        comments = comments.filter { !deleted.contains($0.value.taskID) }
        gitHubLinks = gitHubLinks.filter { !deleted.contains($0.value.taskID) }
        gitHubLinkRemovals = gitHubLinkRemovals.filter { !deleted.contains($0.value.taskID) }
        relations = relations.filter { deleted.isDisjoint(with: [$0.value.taskID, $0.value.otherTaskID]) }
    }
}
