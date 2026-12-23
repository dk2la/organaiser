extension ActivityEntry {
    /// E.g. `Added the Relation “T-1 blocks T-2”`; nil when the change is of another record.
    func relationSummary(of change: RecordChange) -> String? {
        guard let relation = (change.after ?? change.before)?.relation else { return nil }
        let verb = change.before == nil ? "Added" : change.after == nil ? "Removed" : "Changed"
        return "\(verb) the Relation “\(relation.text(key: key(of:)))”"
    }

    /// Whether the change only follows from marking a Task as a duplicate: the Task moves to the reserved Status,
    /// which may be new.
    func isToldByDuplicate(_ change: RecordChange) -> Bool {
        let record = change.after ?? change.before
        if record?.status?.isDuplicate == true { return true }
        guard let task = record?.task, let before = change.before?.task, before.movedOnly(to: task)
        else { return false }
        return changes.contains { $0.before == nil && $0.after?.relation?.duplicateID == task.id }
    }

    /// The Task key at the time of the change, for a Task the entry changed or a changed record belongs to.
    func key(of task: Task.ID) -> TaskKey? {
        changes.lazy.compactMap { ($0.after ?? $0.before)?.task }.first { $0.id == task }?.key
            ?? relatedTasks?.first { $0.id == task }?.key
    }
}

private extension Relation {
    /// The Task it marks as a duplicate.
    var duplicateID: Task.ID? { kind == .duplicate ? taskID : nil }
}
