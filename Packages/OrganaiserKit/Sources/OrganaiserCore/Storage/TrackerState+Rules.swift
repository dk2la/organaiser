extension TrackerState {
    /// Why the data breaks a rule that commands keep, or nil. Commands check their own input;
    /// this guards generic changes such as undo, which restore old records next to newer ones.
    /// Worded to follow "This change can no longer be undone: ".
    var ruleViolation: String? {
        let keys = Dictionary(grouping: projects.values) { $0.key.uppercased() }
        if let key = keys.filter({ $0.value.count > 1 }).keys.min() {
            return "another Project now uses the Project key \(key)."
        }
        if let task = tasks.values.first(where: { $0.projectID.map { projects[$0] == nil } ?? false }) {
            return "the Project still has Tasks, such as \(task.key)."
        }
        if let note = notes.values.first(where: { $0.projectID.map { projects[$0] == nil } ?? false }) {
            return "the Project still has Notes, such as “\(note.title)”."
        }
        let mismatched = tasks.values.filter { task in
            task.key.prefix != (task.projectID.flatMap { projects[$0]?.key } ?? TaskKey.noProjectPrefix)
        }
        if let task = mismatched.min(by: { $0.key.description < $1.key.description }) {
            return "Task \(task.key) no longer matches its Project key."
        }
        return nil
    }
}
