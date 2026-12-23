import Foundation

/// Creates several Tasks as one change: one Activity log entry, undone together.
public struct CreateTasks: Command, Hashable {
    public static let name = "create_tasks"
    public static let summary = """
        Create several Tasks in one step, each with its own fields. If one of them is invalid none is created, and \
        the error names it. The whole call is one Activity log entry, undone together. A Task can list its subtasks, \
        and they theirs. Returns the new Tasks in the order given, each followed by its subtasks. A Task lands \
        in the first Backlog Status of its Project unless a status or a category is given.
        """
    public static let argumentDescriptions = ["tasks": "The Tasks to create, in order; at least one."]

    public var tasks: [NewTask]

    public init(_ tasks: [NewTask]) {
        self.tasks = tasks
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> [Task] {
        guard !tasks.isEmpty else {
            throw .validation(field: "tasks", message: "Give at least one Task to create.")
        }
        var created: [Task] = []
        try context.createTasks(tasks, at: "tasks", below: nil, adding: &created)
        return created
    }
}

extension CommandContext {
    /// Creates `tasks`, each followed by its subtasks. `path` leads to them in the command's arguments, for errors.
    mutating func createTasks(
        _ tasks: [NewTask], at path: String, below parent: Task?, adding created: inout [Task]
    ) throws(CommandError) {
        for (index, new) in tasks.enumerated() {
            let path = "\(path)[\(index)]"
            let task: Task
            do throws(CommandError) {
                task = try createTask(new, below: parent)
            } catch {
                let title = new.title.trimmingCharacters(in: .whitespacesAndNewlines)
                throw .item(path: path, name: title, error: error)
            }
            created.append(task)
            try createTasks(new.subtasks ?? [], at: "\(path).subtasks", below: task, adding: &created)
        }
    }

    /// Creates the Task without its subtasks, as a subtask of `parent` if there is one.
    mutating func createTask(_ new: NewTask, below parent: Task? = nil) throws(CommandError) -> Task {
        let clearing = Set(new.clear ?? [])
        if parent != nil, new.fields.parent != nil || clearing.contains(.parent) {
            throw .validation(field: "parent", message: """
                A Task listed in subtasks is a subtask of that Task: leave parent out.
                """)
        }
        return try createTask(
            title: new.title, status: try new.fields.statusChoice(), note: new.note, properties: new.fields,
            clearing: clearing, parent: parent)
    }
}

/// One Task of `CreateTasks`. In JSON its fields stand next to the title.
public struct NewTask: Hashable, Codable, Sendable, ArgumentsDescribing {
    public static let argumentDescriptions = TaskFields.argumentDescriptions.merging([
        "title": "The Task's title.",
        "note": "The id of the Note the Task comes from (as list_notes returns it); omit when it comes from no Note.",
        "clear": """
            The fields the Task is to be without, e.g. priority. It matters for a subtask, which takes some from its \
            parent, and for the sprint, which some Projects fill in.
            """,
        "subtasks": """
            Tasks to create as subtasks of this one, in order, each with fields and subtasks of its own.
            """
    ]) { $1 }

    public var title: String
    /// The Note the Task comes from (it then lists the Task); nil for none.
    public var note: Note.ID?
    public var fields: TaskFields
    /// The fields the Task is to be without, although it would take them from its parent; nil for none.
    public var clear: [ClearableTaskField]?
    /// Created with the Task as its subtasks, in order; nil for none.
    public var subtasks: [NewTask]?

    public init(
        title: String, note: Note.ID? = nil, fields: TaskFields = TaskFields(), clear: [ClearableTaskField]? = nil,
        subtasks: [NewTask]? = nil
    ) {
        self.title = title
        self.note = note
        self.fields = fields
        self.clear = clear
        self.subtasks = subtasks
    }

    private enum CodingKeys: String, CodingKey {
        case title, note, clear, subtasks
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decode(String.self, forKey: .title)
        note = try container.decodeIfPresent(Note.ID.self, forKey: .note)
        clear = try container.decodeIfPresent([ClearableTaskField].self, forKey: .clear)
        subtasks = try container.decodeIfPresent([NewTask].self, forKey: .subtasks)
        fields = try TaskFields(from: decoder)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(title, forKey: .title)
        try container.encodeIfPresent(note, forKey: .note)
        try container.encodeIfPresent(clear, forKey: .clear)
        try container.encodeIfPresent(subtasks, forKey: .subtasks)
        try fields.encode(to: encoder)
    }
}
