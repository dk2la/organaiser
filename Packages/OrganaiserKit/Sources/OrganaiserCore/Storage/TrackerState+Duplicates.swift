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
    /// moved to another Project since, or Backlog when that one is gone.
    func status(of task: Task, before relation: Relation) throws(CommandError) -> Status {
        if let previous = relation.previousStatusID.flatMap({ statuses[$0] }) {
            if previous.projectID == task.projectID { return previous }
            if let counterpart = statuses(of: task.projectID).counterpart(of: previous) { return counterpart }
        }
        return try backlog(of: task.projectID)
    }
}
