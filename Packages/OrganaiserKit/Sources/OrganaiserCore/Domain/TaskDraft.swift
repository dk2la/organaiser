import Foundation

/// A Task that is written but not created: what was filled in when the user saved it for later. It syncs, but it is
/// not a Task: it has no Task key and is in no view, search or count.
public struct TaskDraft: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var content: TaskDraftContent
    public let createdAt: Date
    /// When the content last changed.
    public var updatedAt: Date

    public init(id: UUID, content: TaskDraftContent, createdAt: Date, updatedAt: Date) {
        self.id = id
        self.content = content
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    /// What a list calls it: the title, else the beginning of the description.
    var name: String {
        let title = content.task.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard title.isEmpty else { return title }
        let text = (content.task.fields.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let line = String(text.prefix { !$0.isNewline })
        return line.count > 40 ? line.prefix(40) + "…" : line
    }
}

/// The fields of a draft: one JSON object with those of `NewTask`, so a field a Task gets later needs nothing here.
/// What this version cannot read, because a later one wrote it, is kept for that version.
public struct TaskDraftContent: Hashable, Codable, Sendable {
    /// The Project, which may be in Trash or gone. A draft holds the id because a Project key can change; the
    /// `projectKey` of `task` is set only when it named no Project.
    var projectID: Project.ID?
    public internal(set) var task: NewTask
    /// Fields and values of a later version, by JSON name.
    private var unknown: [String: JSONValue] = [:]

    private static let projectField = "projectID"

    init(projectID: Project.ID? = nil, task: NewTask) {
        self.projectID = projectID
        self.task = task
    }

    public init(from decoder: any Decoder) throws {
        var fields = try [String: JSONValue](from: decoder).filter { $0.value != .null }
        if case .string(let text) = fields[Self.projectField], let id = UUID(uuidString: text) {
            projectID = id
            fields[Self.projectField] = nil
        }
        (task, unknown) = NewTask.reading(fields)
    }

    public func encode(to encoder: any Encoder) throws {
        var fields = unknown.merging(task.jsonFields) { $1 }
        if let projectID { fields[Self.projectField] = .string(projectID.uuidString) }
        try fields.encode(to: encoder)
    }

    /// Whether there is no text to keep. Properties alone do not make a draft.
    var isEmpty: Bool {
        [task.title, task.fields.description ?? ""].allSatisfy {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    /// This content with what `old`, which it replaces, holds for a later version, unless it has a value of its own.
    func keepingUnknownFields(of old: TaskDraftContent) -> TaskDraftContent {
        var result = self
        let own = task.jsonFields
        result.unknown = old.unknown.filter { name, _ in
            own[name] == nil && !(name == Self.projectField && projectID != nil)
        }
        return result
    }
}

extension NewTask {
    /// The fields that are set, by JSON name.
    var jsonFields: [String: JSONValue] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return (try? JSONDecoder().decode([String: JSONValue].self, from: data)) ?? [:]
    }

    /// The Task with exactly these fields; nil when it does not take all of them.
    init?(jsonFields: [String: JSONValue]) {
        guard let data = try? JSONEncoder().encode(jsonFields),
              let task = try? JSONDecoder().decode(NewTask.self, from: data),
              task.jsonFields.count == jsonFields.count else { return nil }
        self = task
    }

    /// The Task with those of `fields` it can take, and the others.
    fileprivate static func reading(_ fields: [String: JSONValue]) -> (NewTask, rest: [String: JSONValue]) {
        var accepted = fields
        if accepted["title"] == nil { accepted["title"] = .string("") }
        if let task = NewTask(jsonFields: accepted) { return (task, [:]) }
        var task = NewTask(title: "")
        var rest: [String: JSONValue] = [:]
        accepted = task.jsonFields
        for (name, value) in fields {
            if let more = NewTask(jsonFields: accepted.merging([name: value]) { $1 }) {
                task = more
                accepted[name] = value
            } else {
                rest[name] = value
            }
        }
        return (task, rest)
    }
}
