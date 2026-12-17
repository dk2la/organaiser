import Foundation

extension TrackerState {
    /// The Task a command argument refers to: its Task key ("T-3", any letter case), one of its
    /// aliases (a key it had before it moved) or its id (UUID string). A current key wins over an alias.
    /// A Task in Trash is not found for editing: it throws `.inTrash`.
    func task(referencedBy reference: String) throws(CommandError) -> Task {
        let reference = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        if let task = Self.task(referencedBy: reference, in: tasks.values.filter { !$0.isInTrash }) { return task }
        if let task = Self.task(referencedBy: reference, in: tasks.values.filter(\.isInTrash)) {
            throw .inTrash("Task \(task.key) “\(task.title)”")
        }
        throw .notFound("The Task “\(reference)”")
    }

    private static func task(referencedBy reference: String, in candidates: [Task]) -> Task? {
        if let id = UUID(uuidString: reference), let task = candidates.first(where: { $0.id == id }) { return task }
        let matches = { (key: TaskKey) in key.description.caseInsensitiveCompare(reference) == .orderedSame }
        if let task = candidates.first(where: { matches($0.key) }) { return task }
        return candidates.first { $0.aliases?.contains(where: matches) ?? false }
    }
}
