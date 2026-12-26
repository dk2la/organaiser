import Foundation

/// A draft as it can be used now.
public struct SavedDraft: Identifiable, Hashable, Codable, Sendable {
    public let id: TaskDraft.ID
    /// Ready to be created once it has a title: Status, labels and parent are ids, and what is gone is left out.
    public let task: NewTask
    /// The names of the fields that are left out, in whole or in part: what they refer to is in Trash, gone or never
    /// existed, or a later version of the app wrote them.
    public let dropped: [String]
    public let createdAt: Date
    public let updatedAt: Date
}

/// Descriptions the draft commands share.
enum DraftArguments {
    static let draft = "The id of the draft, as list_drafts returns it."
}

extension TrackerState {
    func requireDraft(_ id: TaskDraft.ID) throws(CommandError) -> TaskDraft {
        guard let draft = taskDrafts[id] else { throw .notFound("The draft") }
        return draft
    }
}

extension CommandContext {
    /// `task` as a draft stores it: with ids, so renaming the Project, the Status, a label or the epic later changes
    /// nothing.
    /// A reference to nothing is kept as it is written; it must not cost the user the text.
    func draftContent(_ task: NewTask) -> TaskDraftContent {
        TaskDraftContent(task: withIDs(task, inheriting: nil, state.sprints(at: now, known: sprintIndex)))
    }

    /// `inherited` is the Project of the Task this one is a subtask of.
    private func withIDs(_ task: NewTask, inheriting inherited: Project.ID?, _ sprints: SprintIndex) -> NewTask {
        var result = task
        let project = task.fields.projectKey.flatMap(state.project(withKey:))
        let parent = task.fields.parent.flatMap { try? state.task(referencedBy: $0) }
        let home = task.isWithoutProject ? nil : project?.id ?? parent?.projectID ?? inherited
        if let project { result.fields.projectKey = project.id.uuidString }
        if let parent { result.fields.parent = parent.id.uuidString }
        let homeKey = home.flatMap { state.projects[$0]?.key }
        if let status = task.fields.status {
            let placed = placed(TaskFields(projectKey: homeKey, status: status))
            result.fields.status = placed?.statusID.uuidString ?? status
        }
        if task.fields.epic != nil || task.fields.milestone != nil, let placed = placed(
            TaskFields(projectKey: homeKey, epic: task.fields.epic, milestone: task.fields.milestone)) {
            result.fields.epic = placed.epicID?.uuidString
            result.fields.milestone = placed.milestoneID?.uuidString
        }
        // A new Task has no labels, so adding some is the same as setting them.
        let labels = (task.fields.labels ?? []) + (task.fields.addLabels ?? [])
        result.fields.labels = labels.isEmpty ? nil : labels.map { reference in
            (try? state.label(reference, forTasksIn: home, field: "labels"))?.id.uuidString ?? reference
        }
        result.fields.addLabels = nil
        result.fields.removeLabels = nil
        result.fields.useSprintID(in: home.flatMap { state.projects[$0] }, sprints)
        if task.fields.description == "" { result.fields.description = nil }
        if task.fields.agent == "" { result.fields.agent = nil }
        if task.clear?.isEmpty ?? false { result.clear = nil }
        let subtasks = task.subtasks ?? []
        result.subtasks = subtasks.isEmpty ? nil : subtasks.map { withIDs($0, inheriting: home, sprints) }
        return result
    }

    /// The Task a new one with these fields would be; nil when they do not fit.
    private func placed(_ fields: TaskFields) -> Task? {
        var scratch = self
        return try? scratch.createTask(NewTask(title: "-", fields: fields))
    }

    func savedDraft(_ draft: TaskDraft) -> SavedDraft {
        var scratch = self
        let (task, dropped) = scratch.usable(draft.content.task, below: nil)
        return SavedDraft(
            id: draft.id, task: task, dropped: dropped + draft.content.unknown.keys.sorted(),
            createdAt: draft.createdAt, updatedAt: draft.updatedAt)
    }

    /// `stored` without the fields it could not be created with. Each field is tried by creating the Task, so every
    /// rule of a Task counts, also those of fields added later. Run it on a scratch copy: the Task stays there when it
    /// has subtasks, for them to be tried below it.
    mutating func usable(_ stored: NewTask, below parent: Task?) -> (task: NewTask, dropped: [String]) {
        var stored = stored
        let subtasks = stored.subtasks ?? []
        stored.subtasks = nil
        if let project = stored.fields.projectKey.flatMap(UUID.init(uuidString:)).flatMap({ state.projects[$0] }) {
            stored.fields.projectKey = project.key
        }
        var (task, dropped) = canCreate(stored, below: parent) ? (stored, []) : fieldsThatFit(stored, below: parent)
        guard !subtasks.isEmpty else { return (task, dropped) }
        guard let created = try? createTask(task.titled("-"), below: parent) else {
            return (task, dropped + ["subtasks"])
        }
        var kept: [NewTask] = []
        var losesSome = false
        for subtask in subtasks {
            let (task, dropped) = usable(subtask, below: created)
            kept.append(task)
            losesSome = losesSome || !dropped.isEmpty
        }
        task.subtasks = kept
        if losesSome { dropped.append("subtasks") }
        return (task, dropped)
    }

    /// Takes the fields one by one, and those that are lists item by item.
    private func fieldsThatFit(_ stored: NewTask, below parent: Task?) -> (task: NewTask, dropped: [String]) {
        var task = NewTask(title: stored.title)
        var fields = task.jsonFields
        func take(_ name: String, _ value: JSONValue) -> Bool {
            guard let more = NewTask(jsonFields: fields.merging([name: value]) { $1 }), canCreate(more, below: parent)
            else { return false }
            task = more
            fields[name] = value
            return true
        }
        var dropped: [String] = []
        // The Project and the parent first, and what is not taken from it: the Status and the labels depend on them.
        let first = ["projectKey", "parent", "clear"]
        let all = stored.jsonFields
        for name in first + all.keys.filter({ !first.contains($0) && $0 != "title" }).sorted() {
            guard let value = all[name], !take(name, value) else { continue }
            dropped.append(name)
            guard case .array(let items) = value else { continue }
            var kept: [JSONValue] = []
            for item in items where take(name, .array(kept + [item])) { kept.append(item) }
        }
        return (task, dropped)
    }

    private func canCreate(_ task: NewTask, below parent: Task?) -> Bool {
        var scratch = self
        return (try? scratch.createTask(task.titled("-"), below: parent)) != nil
    }
}

extension NewTask {
    /// Whether it is to have no Project, although its parent has one.
    var isWithoutProject: Bool { clear?.contains(.projectKey) ?? false }
}

private extension NewTask {
    func titled(_ title: String) -> NewTask {
        var result = self
        result.title = title
        return result
    }
}
