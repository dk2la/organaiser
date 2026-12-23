import Foundation

extension TrackerState {
    /// The Task a command argument refers to: its Task key ("T-3", any letter case), one of its
    /// aliases (a key it had before it moved or was renumbered) or its id (UUID string).
    /// The Task that holds a key wins over one that has it as an alias, also when it is in Trash.
    /// Of two Tasks with the same alias (both had the key after a key clash) the earlier one wins.
    /// A Task in Trash is not found for editing: it throws `.inTrash`.
    func task(referencedBy reference: String) throws(CommandError) -> Task {
        let reference = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let task = heldTask(referencedBy: reference) ?? aliasedTask(referencedBy: reference) else {
            throw .notFound("The Task “\(reference)”")
        }
        if task.isInTrash { throw .inTrash("Task \(task.key) “\(task.title)”") }
        return task
    }

    private func heldTask(referencedBy reference: String) -> Task? {
        if let id = UUID(uuidString: reference), let task = tasks[id] { return task }
        return earliest(tasks.values.filter { $0.key.matches(reference) })
    }

    private func aliasedTask(referencedBy reference: String) -> Task? {
        let matching = tasks.values.filter { $0.aliases?.contains { $0.matches(reference) } ?? false }
        return earliest(matching.filter { !$0.isInTrash }) ?? earliest(matching)
    }

    private func earliest(_ candidates: [Task]) -> Task? {
        candidates.min { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
    }
}

private extension TaskKey {
    func matches(_ reference: String) -> Bool {
        description.caseInsensitiveCompare(reference) == .orderedSame
    }
}
