import Foundation

extension TrackerState {
    /// The Task a command argument refers to: its Task key ("T-3", any letter case), one of its
    /// aliases (a key it had before it moved) or its id (UUID string). A current key wins over an alias.
    func task(referencedBy reference: String) throws(CommandError) -> Task {
        let reference = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = UUID(uuidString: reference), let task = tasks[id] { return task }
        let matches = { (key: TaskKey) in key.description.caseInsensitiveCompare(reference) == .orderedSame }
        if let task = tasks.values.first(where: { matches($0.key) }) { return task }
        if let task = tasks.values.first(where: { $0.aliases?.contains(where: matches) ?? false }) { return task }
        throw .notFound("The Task “\(reference)”")
    }
}
