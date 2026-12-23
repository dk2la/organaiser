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
        if let task = tasks.values.first(where: { !$0.isInTrash && trashedProject($0.projectID) != nil }),
           let project = trashedProject(task.projectID) {
            return "Task \(task.key) would leave Trash while its Project \(project.key) is in Trash."
        }
        if let note = notes.values.first(where: { !$0.isInTrash && trashedProject($0.projectID) != nil }),
           let project = trashedProject(note.projectID) {
            return "Note “\(note.title)” would leave Trash while its Project \(project.key) is in Trash."
        }
        let mismatched = tasks.values.filter { task in
            task.key.prefix != (task.projectID.flatMap { projects[$0]?.key } ?? TaskKey.noProjectPrefix)
        }
        if let task = mismatched.min(by: { $0.key.description < $1.key.description }) {
            return "Task \(task.key) no longer matches its Project key."
        }
        let withoutStatus = tasks.values.filter { statuses[$0.statusID] == nil }
        if let task = withoutStatus.min(by: { $0.key.description < $1.key.description }) {
            return "Task \(task.key) would be in a Status that does not exist."
        }
        if let task = tasksInForeignStatuses.min(by: { $0.key.description < $1.key.description }) {
            let status = statuses[task.statusID]
            let owner = status?.projectID.map { projects[$0].map { "Project \($0.key)" } ?? "a deleted Project" }
                ?? "the Tasks without a Project"
            return "Task \(task.key) would be in “\(status?.name ?? "")”, which is a Status of \(owner), "
                + "and each Project has its own Statuses now."
        }
        let opposite = relations.values.filter { $0.kind == .blocks && relations[$0.reversed.id] != nil }
        let clashes = opposite.compactMap { relation in
            tasks[relation.taskID].flatMap { task in tasks[relation.otherTaskID].map { [task.key, $0.key] } }
        }
        if let keys = clashes.map({ $0.map(\.description).sorted() }).min(by: { $0[0] < $1[0] }) {
            return "\(keys[0]) and \(keys[1]) would block each other."
        }
        return nil
    }
}
