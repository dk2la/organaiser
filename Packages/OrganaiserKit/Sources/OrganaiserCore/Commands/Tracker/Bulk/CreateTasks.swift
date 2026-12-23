import Foundation

/// Creates several Tasks as one change: one Activity log entry, undone together.
public struct CreateTasks: Command, Hashable {
    public static let name = "create_tasks"
    public static let summary = """
        Create several Tasks in one step, each with its own fields. If one of them is invalid none is created, and \
        the error names it. The whole call is one Activity log entry, undone together. Returns the new Tasks in the \
        order given. A Task lands in the first Backlog Status of its Project unless a status or a category is given.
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
        for (index, task) in tasks.enumerated() {
            do throws(CommandError) {
                created.append(try context.createTask(
                    title: task.title, projectKey: task.fields.projectKey, status: try task.fields.statusChoice(),
                    note: task.note, properties: task.fields))
            } catch {
                let title = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
                throw .item(path: "tasks[\(index)]", name: title, error: error)
            }
        }
        return created
    }
}

/// One Task of `CreateTasks`. In JSON its fields stand next to the title.
public struct NewTask: Hashable, Codable, Sendable, ArgumentsDescribing {
    public static let argumentDescriptions = TaskFields.argumentDescriptions.merging([
        "title": "The Task's title.",
        "note": "The id of the Note the Task comes from (as list_notes returns it); omit when it comes from no Note."
    ]) { $1 }

    public var title: String
    /// The Note the Task comes from (it then lists the Task); nil for none.
    public var note: Note.ID?
    public var fields: TaskFields

    public init(title: String, note: Note.ID? = nil, fields: TaskFields = TaskFields()) {
        self.title = title
        self.note = note
        self.fields = fields
    }

    private enum CodingKeys: String, CodingKey {
        case title, note
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decode(String.self, forKey: .title)
        note = try container.decodeIfPresent(Note.ID.self, forKey: .note)
        fields = try TaskFields(from: decoder)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(title, forKey: .title)
        try container.encodeIfPresent(note, forKey: .note)
        try fields.encode(to: encoder)
    }
}
