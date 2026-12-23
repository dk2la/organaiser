import Foundation

/// A draft as it can be used now.
public struct SavedDraft: Identifiable, Hashable, Codable, Sendable {
    public let id: TaskDraft.ID
    /// Ready to be created once it has a title: Status and labels are ids, and what is gone is left out.
    public let task: NewTask
    /// The names of the fields that are left out, in whole or in part, because what they refer to is in Trash, gone
    /// or never existed.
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
    /// `task` as a draft stores it: with ids, so renaming the Project, the Status or a label later changes nothing.
    /// A reference to nothing is kept as it is written; it must not cost the user the text.
    func draftContent(_ task: NewTask) -> TaskDraftContent {
        var content = TaskDraftContent(task: task)
        let project = task.fields.projectKey.flatMap(state.project(withKey:))
        if let project {
            content.projectID = project.id
            content.task.fields.projectKey = nil
        }
        if let status = task.fields.status {
            var scratch = self
            let placed = try? scratch.createTask(
                title: "-", projectKey: task.fields.projectKey, status: .nameOrID(status), note: nil,
                properties: TaskFields())
            content.task.fields.status = placed?.statusID.uuidString ?? status
        }
        // A new Task has no labels, so adding some is the same as setting them.
        let labels = (task.fields.labels ?? []) + (task.fields.addLabels ?? [])
        content.task.fields.labels = labels.isEmpty ? nil : labels.map { reference in
            (try? state.label(reference, forTasksIn: project?.id, field: "labels"))?.id.uuidString ?? reference
        }
        content.task.fields.addLabels = nil
        content.task.fields.removeLabels = nil
        if task.fields.description == "" { content.task.fields.description = nil }
        if task.fields.agent == "" { content.task.fields.agent = nil }
        return content
    }

    func savedDraft(_ draft: TaskDraft) -> SavedDraft {
        let (task, dropped) = usable(draft.content)
        return SavedDraft(
            id: draft.id, task: task, dropped: dropped, createdAt: draft.createdAt, updatedAt: draft.updatedAt)
    }

    /// The Task a draft stands for, without the fields it could not be created with. Each field is tried by creating
    /// the Task on the side, so every rule of a Task counts, also those of fields added later.
    private func usable(_ content: TaskDraftContent) -> (task: NewTask, dropped: [String]) {
        var stored = content.task
        if let id = content.projectID, let project = state.projects[id] { stored.fields.projectKey = project.key }
        let projectIsGone = content.projectID != nil && stored.fields.projectKey == nil
        if !projectIsGone, canCreate(stored) { return (stored, []) }

        var fields = NewTask(title: stored.title).jsonFields
        var task = NewTask(title: stored.title)
        func take(_ name: String, _ value: JSONValue) -> Bool {
            guard let more = NewTask(jsonFields: fields.merging([name: value]) { $1 }), canCreate(more) else {
                return false
            }
            task = more
            fields[name] = value
            return true
        }
        var dropped = projectIsGone ? ["projectKey"] : []
        let others = stored.jsonFields.filter { !["title", "projectKey"].contains($0.key) }
        // The Project first: the Status and the labels depend on it.
        let project = stored.jsonFields.filter { $0.key == "projectKey" }
        for (name, value) in Array(project) + others.sorted(by: { $0.key < $1.key }) {
            if take(name, value) { continue }
            dropped.append(name)
            guard case .array(let items) = value else { continue }
            var kept: [JSONValue] = []
            for item in items where take(name, .array(kept + [item])) { kept.append(item) }
        }
        return (task, dropped)
    }

    private func canCreate(_ task: NewTask) -> Bool {
        var scratch = self
        var task = task
        task.title = "-"
        return (try? scratch.createTask(task)) != nil
    }
}
