import Foundation

extension TrackerState {
    /// Everything in Trash, most recently deleted first. Tasks and Notes that went to Trash with their
    /// Project are counted on the Project's entry instead of listed on their own, and so are subtasks on the entry
    /// of the Task that took them along.
    public var trashEntries: [TrashEntry] {
        let projectEntries = projects.values.compactMap { project -> TrashEntry? in
            guard let deletedAt = project.deletedAt else { return nil }
            return TrashEntry(
                id: project.id, kind: .project, title: project.name, key: project.key, deletedAt: deletedAt,
                taskCount: tasks.values.filter { $0.projectID == project.id && wentToTrashWithProject($0) }.count,
                noteCount: notes.values.filter { $0.projectID == project.id && wentToTrashWithProject($0) }.count)
        }
        let subtaskCounts = Dictionary(
            tasks.values.filter(wentToTrashWithTask).compactMap { $0.deletedWithTask.map { ($0, 1) } },
            uniquingKeysWith: +)
        let taskEntries = tasks.values.compactMap { task -> TrashEntry? in
            wentToTrashWithProject(task) || wentToTrashWithTask(task)
                ? nil : trashEntry(of: task, subtaskCount: subtaskCounts[task.id] ?? 0)
        }
        let noteEntries = notes.values.compactMap { note -> TrashEntry? in
            guard let deletedAt = note.deletedAt, !wentToTrashWithProject(note) else { return nil }
            return TrashEntry(
                id: note.id, kind: .note, title: note.title,
                projectKey: note.projectID.flatMap { projects[$0]?.key }, deletedAt: deletedAt)
        }
        return (projectEntries + taskEntries + noteEntries).sorted {
            ($0.deletedAt, $1.title.localizedLowercase, $1.id.uuidString)
                > ($1.deletedAt, $0.title.localizedLowercase, $0.id.uuidString)
        }
    }

    private func trashEntry(of task: Task, subtaskCount: Int) -> TrashEntry? {
        task.deletedAt.map { deletedAt in
            TrashEntry(
                id: task.id, kind: .task, title: task.title, key: task.key.description,
                projectKey: task.projectID.flatMap { projects[$0]?.key }, deletedAt: deletedAt,
                taskCount: subtaskCount)
        }
    }

    /// The Trash entry with this id, also for a Task or Note that went to Trash with its Project or its parent.
    func trashEntry(for id: UUID) -> TrashEntry? {
        if let entry = trashEntries.first(where: { $0.id == id }) { return entry }
        if let entry = tasks[id].flatMap({ trashEntry(of: $0, subtaskCount: tasksInTrash(with: id).count) }) {
            return entry
        }
        if let note = notes[id], let deletedAt = note.deletedAt {
            return TrashEntry(
                id: id, kind: .note, title: note.title,
                projectKey: note.projectID.flatMap { projects[$0]?.key }, deletedAt: deletedAt)
        }
        return nil
    }

    /// The Trash entry with this id, or an error saying why there is none.
    func requireTrashEntry(_ id: UUID) throws(CommandError) -> TrashEntry {
        if let entry = trashEntry(for: id) { return entry }
        let live = tasks[id].map { "Task \($0.key) “\($0.title)”" }
            ?? notes[id].map { "Note “\($0.title)”" }
            ?? projects[id].map { "Project \($0.key) “\($0.name)”" }
        if let live {
            throw .validation(field: "item", message: "\(live) is not in Trash.")
        }
        throw .notFound("The item in Trash")
    }

    /// Whether `task` is in Trash only because its Project is.
    func wentToTrashWithProject(_ task: Task) -> Bool {
        task.isInTrash && task.deletedWithProject == true && task.projectID.flatMap { projects[$0] }?.isInTrash == true
    }

    /// Whether `task` is in Trash only because a Task above it is. Two devices can each say that one of two Tasks took
    /// the other along; then neither did, so that both stay in the list.
    func wentToTrashWithTask(_ task: Task) -> Bool {
        guard task.isInTrash, let root = task.deletedWithTask.flatMap({ tasks[$0] }) else { return false }
        return root.isInTrash && root.deletedWithTask == nil
    }

    /// The Tasks that leave Trash together with this one: those it took along, or, when it was taken along itself,
    /// those of them that are below it.
    func tasksInTrash(with id: Task.ID) -> [Task] {
        guard let task = tasks[id], wentToTrashWithTask(task) else {
            return tasks.values.filter { $0.deletedWithTask == id && wentToTrashWithTask($0) }
        }
        let group = tasks.values.filter { $0.isInTrash && $0.deletedWithTask == task.deletedWithTask && $0.id != id }
        return group.filter { isSubtask($0.id, of: id) }
    }

    /// Whether `note` is in Trash only because its Project is.
    func wentToTrashWithProject(_ note: Note) -> Bool {
        note.isInTrash && note.deletedWithProject == true && note.projectID.flatMap { projects[$0] }?.isInTrash == true
    }

    /// The Project with this id when it is in Trash.
    func trashedProject(_ id: Project.ID?) -> Project? {
        id.flatMap { projects[$0] }.flatMap { $0.isInTrash ? $0 : nil }
    }
}
