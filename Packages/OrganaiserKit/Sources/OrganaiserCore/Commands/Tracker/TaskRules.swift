import Foundation

/// How a command names the Status to put a Task in.
enum StatusChoice: Hashable, Sendable {
    case id(Status.ID)
    case nameOrID(String)
    /// The first Status of the category; a Task that already is in the category stays where it is.
    case category(StatusCategory)
}

/// Creating and changing one Task: the rules all commands share.
extension CommandContext {
    /// Creates a Task in a Project (nil: without one) and a Status (nil: Backlog), with the next Task key.
    /// A subtask takes what is neither given nor cleared from its parent, for which `parent` counts before the one in
    /// `properties`.
    mutating func createTask(
        title: String, status: StatusChoice?, note: Note.ID?, properties: TaskFields,
        clearing: Set<ClearableTaskField> = [], parent: Task? = nil
    ) throws(CommandError) -> Task {
        let title = try Self.validTitle(title)
        var properties = properties
        let parentReference = try clearing.value(of: .parent, given: properties.parent, current: nil)
        let given = try parentReference.map { reference throws(CommandError) in
            try state.task(referencedBy: reference)
        }
        if let parent = parent ?? given { properties.inherit(from: parent, clearing: clearing, in: state) }
        let projectKey = try clearing.value(of: .projectKey, given: properties.projectKey, current: nil)
        let project = try projectKey.map { key throws(CommandError) in
            try state.requireProject(withKey: key)
        }
        let status = if let status {
            try state.status(status, forTaskIn: project?.id)
        } else {
            try state.backlog(of: project?.id)
        }
        let source = try note.map { id throws(CommandError) in try state.requireNote(id) }
        var task = Task(
            id: newID(),
            key: state.nextTaskKey(prefix: project?.key ?? TaskKey.noProjectPrefix),
            title: title,
            statusID: status.id,
            createdAt: now,
            projectID: project?.id,
            noteID: source?.id
        )
        task.enter(status, at: now)
        try properties.applyProperties(to: &task, clearing: clearing, in: state)
        if properties.sprint == nil, !clearing.contains(.sprint), let parent = parent ?? given {
            properties.sprint = sprint(sharedBy: parent, withNew: task)?.uuidString
        }
        try setSprint(of: &task, to: properties.sprint, clearing: clearing)
        task.agent = task.agent.map { state.agentName($0, for: task.id) }
        task = state.add(task)
        return task
    }

    /// Changes the Task `reference` refers to, and puts it at the top of its new group when its Status changes.
    mutating func updateTask(
        _ reference: String, title: String? = nil, fields: TaskFields = TaskFields(),
        clearing: Set<ClearableTaskField> = []
    ) throws(CommandError) -> Task {
        let current = try state.task(referencedBy: reference)
        let wasOpen = state.isOpen(current.id)
        let task = try changeTask(current.id, title: title, fields: fields, clearing: clearing)
        guard fields.changesStatus, task.statusID != current.statusID else { return task }
        if wasOpen { closeRelatives(of: [task.id], keeping: [task.id]) }
        state.placeAtTopOfGroup([task.id], now: now)
        return state.tasks[task.id] ?? task
    }

    /// Changes a Task and leaves its place in the Manual order alone. It moves to its new Project
    /// first, so a Status is one of that Project's; without a Status it takes the counterpart of its current one there.
    /// Its subtasks from the same Project move with it, but for `settled`, which the command moves itself with
    /// what is below them.
    ///
    /// When it can close the Task, call `closeRelatives` after all changes.
    mutating func changeTask(
        _ id: Task.ID, title: String? = nil, fields: TaskFields = TaskFields(),
        clearing: Set<ClearableTaskField> = [], settled: Set<Task.ID> = []
    ) throws(CommandError) -> Task {
        let old = try state.task(referencedBy: id.uuidString)
        let task = try changeTaskAlone(id, title: title, fields: fields, clearing: clearing)
        if fields.parent != nil { try state.checkParent(of: id) }
        if task.projectID != old.projectID { moveSubtasks(of: task, from: old.projectID, besides: settled) }
        return task
    }

    /// Changes a Task without what follows for others: whoever calls it checks its parent (`checkParent(of:)`) and
    /// moves its subtasks along (`moveSubtasks(of:from:besides:)`) once all changes are made.
    mutating func changeTaskAlone(
        _ id: Task.ID, title: String?, fields: TaskFields, clearing: Set<ClearableTaskField>
    ) throws(CommandError) -> Task {
        var task = try state.task(referencedBy: id.uuidString)
        if let title { task.title = try Self.validTitle(title) }
        let projectKey = try clearing.value(of: .projectKey, given: fields.projectKey, current: nil)
        if let projectKey {
            move(&task, to: try state.requireProject(withKey: projectKey))
        } else if clearing.contains(.projectKey) {
            move(&task, to: nil)
        }
        if let choice = try fields.statusChoice() { try move(&task, to: choice) }
        try fields.applyProperties(to: &task, clearing: clearing, in: state)
        try setSprint(of: &task, to: fields.sprint, clearing: clearing)
        task.agent = task.agent.map { state.agentName($0, for: task.id) }
        state.tasks[task.id] = task
        return task
    }

    /// Moves the subtasks of `task` at every depth that are in the Project it left to its new one, in Manual order.
    mutating func moveSubtasks(of task: Task, from old: Project.ID?, besides settled: Set<Task.ID>) {
        let project = task.projectID.flatMap { state.projects[$0] }
        let subtasks = TaskTree(state).allSubtasks(of: task.id, besides: settled)
            .compactMap { state.tasks[$0] }.filter { $0.projectID == old }
        for var subtask in subtasks.sorted(by: { ManualOrder(of: $0) < ManualOrder(of: $1) }) {
            move(&subtask, to: project)
            state.tasks[subtask.id] = subtask
        }
    }

    /// Moves `task` to another Status of its set. It is not stored yet. One that was marked as a duplicate is none
    /// any more.
    mutating func move(_ task: inout Task, to choice: StatusChoice) throws(CommandError) {
        let status = try state.status(choice, forTaskIn: task.projectID, current: task.statusID)
        guard task.statusID != status.id else { return }
        if state.isInDuplicate(task) {
            for relation in state.originals(of: task.id) { state.relations[relation.id] = nil }
        }
        task.enter(status, at: now)
    }

    /// Moves `task` into `project` (nil: out of its Project): it gets the next Task key there and the counterpart
    /// of its Status and of its old Project's labels, and leaves its epic and its sprint. It is not stored yet.
    private mutating func move(_ task: inout Task, to project: Project?) {
        guard task.projectID != project?.id else { return }
        if state.isInDuplicate(task) {
            task.enter(state.requireDuplicate(of: project?.id), at: now)
        } else if let status = state.status(of: task),
           let counterpart = state.statuses(of: project?.id).counterpart(of: status) {
            task.enter(counterpart, at: now)
        }
        task.setLabels(state.labelIDs(of: task, movedTo: project?.id))
        task.epicID = nil
        task.milestoneID = nil
        task.sprintID = nil
        task.projectID = project?.id
        task.rekey(to: state.nextTaskKey(prefix: project?.key ?? TaskKey.noProjectPrefix))
    }

    private static func validTitle(_ title: String) throws(CommandError) -> String {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw .validation(field: "title", message: "A Task needs a title.") }
        return title
    }
}

private extension TrackerState {
    /// The Status `choice` means for a Task of the Project (nil: without a Project) that is in `current`.
    func status(
        _ choice: StatusChoice, forTaskIn projectID: Project.ID?, current: Status.ID? = nil
    ) throws(CommandError) -> Status {
        switch choice {
        case .id(let id):
            return try target(try status(withID: id, forTaskIn: projectID), from: current, field: "statusID")
        case .nameOrID(let text):
            return try target(try status(named: text, forTaskIn: projectID), from: current, field: "status")
        case .category(let category):
            if let status = current.flatMap({ statuses[$0] }), status.category == category { return status }
            guard let first = statuses(in: category, of: projectID).first else {
                throw .notFound("A Status in the category \(category.name)")
            }
            return first
        }
    }

    /// `status`, unless it is Duplicate and the Task is not in it: a Task gets there by a Relation only.
    private func target(
        _ status: Status, from current: Status.ID?, field: String
    ) throws(CommandError) -> Status {
        guard status.isDuplicate, status.id != current else { return status }
        throw .validation(field: field, message: """
            Only a duplicate is in the Status “\(status.name)”: use add_relation with duplicateOf and the other Task.
            """)
    }

    private func status(named text: String, forTaskIn projectID: Project.ID?) throws(CommandError) -> Status {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let set = statuses(of: projectID)
        if let named = set.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return named }
        if Status.isDuplicateName(name) { return .duplicate(of: projectID) }
        if let id = UUID(uuidString: name) { return try status(withID: id, forTaskIn: projectID, field: "status") }
        let owner = if let key = projectID.flatMap({ projects[$0]?.key }) {
            "Project \(key) has"
        } else {
            "Tasks without a Project have"
        }
        let names = set.map { "“\($0.name)”" }.joined(separator: ", ")
        throw .validation(field: "status", message: "\(owner) no Status “\(name)”. The Statuses are \(names).")
    }
}
