import Foundation

extension TrackerState {
    /// The Task a command argument refers to: its Task key ("T-3", any letter case) or its id (UUID string).
    func task(referencedBy reference: String) throws(CommandError) -> Task {
        let reference = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = UUID(uuidString: reference), let task = tasks[id] { return task }
        let byKey = tasks.values.first { $0.key.description.caseInsensitiveCompare(reference) == .orderedSame }
        if let task = byKey { return task }
        throw .notFound("The Task “\(reference)”")
    }
}
