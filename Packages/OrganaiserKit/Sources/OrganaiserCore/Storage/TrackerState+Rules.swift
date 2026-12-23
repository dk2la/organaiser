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
        if let label = labels.values.first(where: { $0.projectID.map { projects[$0] == nil } ?? false }) {
            return "the Project still has labels, such as “\(label.name)”."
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
        return epicProblem ?? sprintPlanProblem ?? repeatedLabelProblem ?? mutualBlockProblem ?? loopProblem
            ?? repeatedSavedViewProblem
    }

    /// A Task below itself.
    private var loopProblem: String? {
        subtaskLoops.flatMap(\.self).min { ($0.key.prefix, $0.key.number) < ($1.key.prefix, $1.key.number) }
            .map { "\($0.key) would be a subtask of itself." }
    }

    /// Why this data leaves a subtask without its parent, or nil. One without it in `earlier` does not count, nor does
    /// a Task that comes back as a whole.
    func missingParentProblem(since earlier: TrackerState) -> String? {
        let orphaned = tasks.values.filter { task in
            guard let parent = task.parentID, tasks[parent] == nil, let before = earlier.tasks[task.id]
            else { return false }
            return before.parentID != parent || earlier.tasks[parent] != nil
        }
        guard let task = orphaned.min(by: { ($0.key.prefix, $0.key.number) < ($1.key.prefix, $1.key.number) })
        else { return nil }
        return task.parentID.map { earlier.tasks[$0] != nil } ?? false
            ? "the Task has subtasks, such as \(task.key)."
            : "the parent of \(task.key) was deleted permanently."
    }

    /// Two Tasks that block each other.
    private var mutualBlockProblem: String? {
        let opposite = relations.values.filter { $0.kind == .blocks && relations[$0.reversed.id] != nil }
        let clashes = opposite.compactMap { relation in
            tasks[relation.taskID].flatMap { task in tasks[relation.otherTaskID].map { [task.key, $0.key] } }
        }
        return clashes.map { $0.map(\.description).sorted() }.min { $0[0] < $1[0] }
            .map { "\($0[0]) and \($0[1]) would block each other." }
    }

    /// Two labels with the same name in the same scope.
    private var repeatedLabelProblem: String? {
        let repeated = labelsByName.filter { $0.value.count > 1 }.keys
        guard let scope = repeated.min(by: { $0.name < $1.name }),
              let name = labelsByName[scope]?.map(\.name).min() else { return nil }
        let owner = scope.projectID.flatMap { projects[$0] }.map { "labels of Project \($0.key)" } ?? "shared labels"
        return "two \(owner) would be named “\(name)”."
    }

    /// Why this data breaks the rule that a Task is not given a label that does not exist, or nil. A label that is
    /// already missing from a Task in `earlier` does not count, nor does a Task that comes back as a whole.
    func missingLabelProblem(since earlier: TrackerState) -> String? {
        let changed = tasks.values.filter { task in
            guard let before = earlier.tasks[task.id], let ids = task.labelIDs else { return false }
            return ids.contains { label($0) == nil && !(before.labelIDs ?? []).contains($0) }
        }
        return changed.min { $0.key.description < $1.key.description }
            .map { "Task \($0.key) would get a label that does not exist." }
    }
}
