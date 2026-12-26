import Foundation

/// The reserved Status Duplicate (see `Status.duplicate(of:)`) and the Tasks in it.
extension TrackerState {
    /// The Statuses to show for a set: those a Task can move to, and Duplicate while a Task is in it.
    func shownStatuses(of projectID: Project.ID?) -> [Status] {
        let own = statuses(of: projectID)
        guard let duplicate = statuses[Status.duplicateID(of: projectID)],
              tasks.values.contains(where: { !$0.isInTrash && $0.statusID == duplicate.id }) else { return own }
        return own + [duplicate]
    }

    func isInDuplicate(_ task: Task) -> Bool { task.statusID == Status.duplicateID(of: task.projectID) }

    /// The Duplicate of the set, added when it is not there yet.
    mutating func requireDuplicate(of projectID: Project.ID?) -> Status {
        let duplicate = Status.duplicate(of: projectID)
        if let status = statuses[duplicate.id] { return status }
        statuses[duplicate.id] = duplicate
        return duplicate
    }

    /// A step of `migrate()`: a Task in the Duplicate of its set gets that Status when it is missing, because the
    /// Task arrived first or another device undid the change that added it.
    mutating func addMissingDuplicates() -> [TrackerChange] {
        var added: [Status] = []
        for task in tasks.values where statuses[task.statusID] == nil && isInDuplicate(task) {
            guard task.projectID.map({ projects[$0] != nil }) ?? true else { continue }
            added.append(requireDuplicate(of: task.projectID))
        }
        return added.sorted { $0.id.uuidString < $1.id.uuidString }.map { .save(.status($0)) }
    }

    /// The Relations that make `task` a duplicate. There can be two only when two devices made them.
    func originals(of task: Task.ID) -> [Relation] {
        relations.values.filter { $0.kind == .duplicate && $0.taskID == task }
            .sorted { $0.id.uuidString < $1.id.uuidString }
    }

    /// Whether `task` is a duplicate of `original`, directly or through other duplicates.
    func isDuplicate(_ task: Task.ID, of original: Task.ID) -> Bool {
        var seen: Set<Task.ID> = []
        var next = [task]
        while let current = next.popLast() {
            guard seen.insert(current).inserted else { continue }
            let originals = originals(of: current).map(\.otherTaskID)
            if originals.contains(original) { return true }
            next += originals
        }
        return false
    }

    /// The Status `task` returns to when it is no duplicate any more: the one it was in, or its counterpart when it
    /// moved to another Project since. When that one was deleted it is the first of the same category, as for the
    /// Tasks that were in it then, and Backlog when nothing is known about it.
    func status(of task: Task, before relation: Relation) throws(CommandError) -> Status {
        if let previous = relation.previousStatusID.flatMap({ statuses[$0] }) {
            if previous.projectID == task.projectID { return previous }
            if let counterpart = statuses(of: task.projectID).counterpart(of: previous) { return counterpart }
        }
        if let deleted = deletedStatuses.last(where: { $0.id == relation.previousStatusID }),
           let status = statuses(in: deleted.category, of: task.projectID).first { return status }
        return try backlog(of: task.projectID)
    }

    /// When `task`, which is in Duplicate, was completed before it was marked as one. The Activity log knows.
    func completionBeforeDuplicate(of task: Task) -> Date? {
        for change in activityLog.reversed().lazy.filter({ $0.touches(.task, task.id) }).flatMap(\.changes) {
            guard let after = change.after?.task, after.id == task.id, let before = change.before?.task,
                  isInDuplicate(after), !isInDuplicate(before) else { continue }
            return before.doneAt
        }
        return nil
    }
}
