import Foundation

extension TrackerState {
    /// Everything in Trash, most recently deleted first. Tasks and Notes that went to Trash with their
    /// Project are counted on the Project's entry instead of listed on their own.
    public var trashEntries: [TrashEntry] {
        let projectEntries = projects.values.compactMap { project -> TrashEntry? in
            guard let deletedAt = project.deletedAt else { return nil }
            return TrashEntry(
                id: project.id, kind: .project, title: project.name, key: project.key, deletedAt: deletedAt,
                taskCount: tasks.values.filter { $0.projectID == project.id && wentToTrashWithProject($0) }.count,
                noteCount: notes.values.filter { $0.projectID == project.id && wentToTrashWithProject($0) }.count)
        }
        let taskEntries = tasks.values.compactMap { task -> TrashEntry? in
            guard let deletedAt = task.deletedAt, !wentToTrashWithProject(task) else { return nil }
            return TrashEntry(
                id: task.id, kind: .task, title: task.title, key: task.key.description,
                projectKey: task.projectID.flatMap { projects[$0]?.key }, deletedAt: deletedAt)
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

    /// The Trash entry with this id, also for a Task or Note that went to Trash with its Project.
    func trashEntry(for id: UUID) -> TrashEntry? {
        if let entry = trashEntries.first(where: { $0.id == id }) { return entry }
        if let task = tasks[id], let deletedAt = task.deletedAt {
            return TrashEntry(
                id: id, kind: .task, title: task.title, key: task.key.description,
                projectKey: task.projectID.flatMap { projects[$0]?.key }, deletedAt: deletedAt)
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

    /// Whether `note` is in Trash only because its Project is.
    func wentToTrashWithProject(_ note: Note) -> Bool {
        note.isInTrash && note.deletedWithProject == true && note.projectID.flatMap { projects[$0] }?.isInTrash == true
    }

    /// The Project with this id when it is in Trash.
    func trashedProject(_ id: Project.ID?) -> Project? {
        id.flatMap { projects[$0] }.flatMap { $0.isInTrash ? $0 : nil }
    }
}
