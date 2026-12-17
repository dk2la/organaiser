import Foundation

extension TrackerState {
    /// The Task a command argument refers to: its Task key (e.g. `T-3`, case-insensitive)
    /// or its id. Throws `notFound` when no Task matches.
    func task(referencedBy reference: String) throws(CommandError) -> Task {
        let reference = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = UUID(uuidString: reference), let task = tasks[id] { return task }
        if let task = tasks.values.first(where: {
            $0.key.description.caseInsensitiveCompare(reference) == .orderedSame
        }) {
            return task
        }
        throw .notFound("The Task “\(reference)”")
    }
}
