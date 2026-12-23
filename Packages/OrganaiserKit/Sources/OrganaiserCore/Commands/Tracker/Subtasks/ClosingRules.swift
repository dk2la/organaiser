extension CommandContext {
    /// Closes what closes together with Tasks that a command just closed: open subtasks with their parent, and a
    /// parent with its last open subtask, at every level. Whether a Task closes by itself is up to the settings of
    /// its own Project. It belongs to the command, so it is in its Activity log entry and undone with it.
    ///
    /// Call it once, after all changes of the command, so that their order does not matter.
    /// - Parameters:
    ///   - wereOpen: the Tasks that the command could close and that were open before it.
    ///   - chosen: the Tasks whose Status the command was asked to set. They keep it.
    mutating func closeRelatives(of wereOpen: Set<Task.ID>, keeping chosen: Set<Task.ID>) {
        var closed = wereOpen.filter(state.isClosed)
        guard !closed.isEmpty, state.projects.values.contains(where: { $0.closesParents || $0.closesSubtasks })
        else { return }
        let tree = TaskTree(state)
        let canClose = { (id: Task.ID, state: TrackerState) in state.isOpen(id) && !chosen.contains(id) }

        var next = Array(closed)
        while let id = next.popLast() {
            guard let category = state.tasks[id].flatMap(state.status(of:))?.category else { continue }
            for subtask in tree.subtasks(of: id)
            where canClose(subtask, state) && state.project(ofTask: subtask)?.closesSubtasks == true {
                close(subtask, as: category)
                closed.insert(subtask)
                next.append(subtask)
            }
        }

        next = Array(closed)
        while let id = next.popLast() {
            guard let parent = tree.parent(of: id), canClose(parent, state),
                  state.project(ofTask: parent)?.closesParents == true else { continue }
            let subtasks = tree.subtasks(of: parent)
            guard subtasks.allSatisfy(state.isClosed) else { continue }
            let isCompleted = subtasks.contains { id in
                state.tasks[id].flatMap(state.status(of:))?.category == .completed
            }
            close(parent, as: isCompleted ? .completed : .canceled)
            next.append(parent)
        }
    }

    /// Moves the Task to the first Status of the category in its set.
    private mutating func close(_ id: Task.ID, as category: StatusCategory) {
        guard var task = state.tasks[id], let status = state.statuses(in: category, of: task.projectID).first
        else { return }
        task.enter(status, at: now)
        state.tasks[id] = task
    }
}

extension TrackerState {
    /// Whether the Task is here, not in Trash and closed.
    func isClosed(_ id: Task.ID) -> Bool {
        guard let task = tasks[id], !task.isInTrash else { return false }
        return status(of: task)?.category.isClosed ?? false
    }

    fileprivate func project(ofTask id: Task.ID) -> Project? { tasks[id]?.projectID.flatMap { projects[$0] } }
}
