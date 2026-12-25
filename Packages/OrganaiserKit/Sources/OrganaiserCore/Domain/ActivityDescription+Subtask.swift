extension ActivityEntry {
    /// E.g. `Made Task T-2 “Book” a subtask of T-1`; nil when that is not all that changed.
    func parentSummary(of change: RecordChange) -> String? {
        guard let before = change.before?.task, let after = change.after?.task, before.parentID != after.parentID
        else { return nil }
        var moved = before
        moved.parentID = after.parentID
        guard moved == after, let name = TrackerRecord.task(after).readableName else { return nil }
        let key = { (id: Task.ID?) in id.flatMap(key(of:))?.description ?? "a deleted Task" }
        return after.parentID == nil
            ? "Detached \(name) from \(key(before.parentID))" : "Made \(name) a subtask of \(key(after.parentID))"
    }

    /// The changed subtasks that only went along with a changed Task above them, by the id of that Task: they are
    /// counted in its text and not told on their own.
    var subtasksAlong: [Task.ID: Set<Task.ID>] {
        var steps: [Task.ID: (step: SubtreeStep, parent: Task.ID?)] = [:]
        for change in changes {
            guard let task = (change.after ?? change.before)?.task, let step = SubtreeStep(change) else { continue }
            steps[task.id] = (step, task.parentID)
        }
        var result: [Task.ID: Set<Task.ID>] = [:]
        for (id, own) in steps {
            var top = id
            var seen: Set<Task.ID> = [id]
            while let parent = steps[top]?.parent, steps[parent]?.step == own.step, seen.insert(parent).inserted {
                top = parent
            }
            if top != id { result[top, default: []].insert(id) }
        }
        return result
    }
}

/// What a command can do to a Task together with its subtasks.
private enum SubtreeStep: Hashable {
    case added, removed, trashed, restored
    case moved(source: Project.ID?, target: Project.ID?)

    /// nil for any other change.
    init?(_ change: RecordChange) {
        switch (change.before?.task, change.after?.task) {
        case (nil, _?): self = .added
        case (_?, nil): self = .removed
        case (let before?, let after?):
            if before.isInTrash != after.isInTrash {
                guard change.isOnlyTrashChange else { return nil }
                self = after.isInTrash ? .trashed : .restored
            } else if before.projectID != after.projectID {
                self = .moved(source: before.projectID, target: after.projectID)
            } else {
                return nil
            }
        case (nil, nil): return nil
        }
    }
}
