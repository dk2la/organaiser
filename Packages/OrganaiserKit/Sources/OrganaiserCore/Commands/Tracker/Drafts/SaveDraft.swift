import Foundation

/// Keeps a Task that is not created yet as a Draft, or replaces what a Draft holds.
public struct SaveDraft: Command {
    public static let name = "save_draft"
    public static let summary = """
        Save a Task that is not created yet as a draft, on every device of the user. A draft is not a Task: it has no \
        Task key and is in no view or search until create_task_from_draft makes it one. The title may be missing, and \
        a Project, Status, label or Note that does not exist is no error; dropped in the result names such fields. \
        Without a title and a description nothing is saved, a draft that is replaced goes, and the result is null.
        """
    public static let argumentDescriptions = NewTask.argumentDescriptions.merging([
        "draft": "The id of the draft to replace, with all its fields, as list_drafts returns it; omit for a new one.",
        "title": "The title so far."
    ]) { $1 }

    /// The draft to replace; one that was deleted meanwhile is saved as a new one.
    public var draft: TaskDraft.ID?
    /// In JSON its fields stand next to `draft`.
    public var task: NewTask

    public init(_ task: NewTask, draft: TaskDraft.ID? = nil) {
        self.draft = draft
        self.task = task
    }

    private enum CodingKeys: String, CodingKey {
        case draft, title, note, clear, subtasks
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        draft = try container.decodeIfPresent(TaskDraft.ID.self, forKey: .draft)
        task = NewTask(
            title: try container.decodeIfPresent(String.self, forKey: .title) ?? "",
            note: try container.decodeIfPresent(Note.ID.self, forKey: .note), fields: try TaskFields(from: decoder),
            clear: try container.decodeIfPresent([ClearableTaskField].self, forKey: .clear),
            subtasks: try container.decodeIfPresent([NewTask].self, forKey: .subtasks))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(draft, forKey: .draft)
        try task.encode(to: encoder)
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> SavedDraft? {
        let current = draft.flatMap { context.state.taskDrafts[$0] }
        var content = context.draftContent(task)
        guard !content.isEmpty else {
            if let current { context.state.taskDrafts[current.id] = nil }
            return nil
        }
        if let current { content = content.keepingUnknownFields(of: current.content) }
        if let current, current.content == content { return context.savedDraft(current) }
        let saved = TaskDraft(
            id: current?.id ?? context.newID(), content: content, createdAt: current?.createdAt ?? context.now,
            updatedAt: context.now)
        context.state.taskDrafts[saved.id] = saved
        return context.savedDraft(saved)
    }
}

/// The drafts, the one changed last first.
public struct ListDrafts: Query {
    public static let name = "list_drafts"
    public static let summary = """
        List the drafts: Tasks written down but not created, the one changed last first. task holds the fields as \
        create_tasks takes them, with ids for Status, labels and parent; dropped names fields left out, in whole or in \
        part, because what they refer to is in Trash or gone, or a later version of the app wrote them.
        """

    public init() {}

    public func execute(in context: inout CommandContext) throws(CommandError) -> [SavedDraft] {
        context.state.taskDrafts.values.sorted {
            ($0.updatedAt, $0.createdAt, $0.id.uuidString) > ($1.updatedAt, $1.createdAt, $1.id.uuidString)
        }.map(context.savedDraft)
    }
}

/// Deletes a draft without creating its Task.
public struct DeleteDraft: Command {
    public static let name = "delete_draft"
    public static let summary = """
        Delete a draft without creating its Task. It does not go to Trash; the deletion can be undone from the \
        Activity log.
        """
    public static let argumentDescriptions = ["draft": DraftArguments.draft]

    public var draft: TaskDraft.ID

    public init(draft: TaskDraft.ID) {
        self.draft = draft
    }

    public func execute(in context: inout CommandContext) throws(CommandError) {
        context.state.taskDrafts[try context.state.requireDraft(draft).id] = nil
    }
}

/// Creates the Task of a draft with its subtasks and removes the draft, as one change.
public struct CreateTaskFromDraft: Command {
    public static let name = "create_task_from_draft"
    public static let summary = """
        Create the Task of a draft and remove the draft, undone together. Fields that list_drafts names in dropped are \
        left out. The draft needs a title, unless task gives the whole Task.
        """
    public static let argumentDescriptions = [
        "draft": DraftArguments.draft,
        "task": "The Task to create instead of what the draft holds, with all its fields; omit to create it as saved."
    ]

    public var draft: TaskDraft.ID
    /// The Task as the user finished it. It is created also when the draft was deleted on another device meanwhile.
    public var task: NewTask?

    public init(draft: TaskDraft.ID, task: NewTask? = nil) {
        self.draft = draft
        self.task = task
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Task {
        let new = if let task {
            task
        } else {
            context.savedDraft(try context.state.requireDraft(draft)).task
        }
        let created = try context.createTask(new)
        var subtasks: [Task] = []
        try context.createTasks(new.subtasks ?? [], at: "subtasks", below: created, adding: &subtasks)
        context.state.taskDrafts[draft] = nil
        return context.state.tasks[created.id] ?? created
    }
}
