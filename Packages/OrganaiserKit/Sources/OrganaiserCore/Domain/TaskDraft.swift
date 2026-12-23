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

    /// What a list calls it: the title, else the beginning of the description or of the first subtask with a text.
    var name: String { content.task.firstText ?? "" }
}

/// The fields of a draft: one JSON object with those of `NewTask`, so a field a Task gets later needs nothing here.
/// What this version cannot read, because a later one wrote it, is kept for that version.
public struct TaskDraftContent: Hashable, Codable, Sendable {
    /// Refers to everything by id, also to the Project in `projectKey`, because names and keys can change. What the
    /// user wrote stands there instead when it named nothing.
    var task: NewTask
    /// Fields and values of a later version, by JSON name.
    private(set) var unknown: [String: JSONValue] = [:]

    init(task: NewTask) {
        self.task = task
    }

    public init(from decoder: any Decoder) throws {
        (task, unknown) = NewTask.reading(try [String: JSONValue](from: decoder).compactMapValues(\.withoutNulls))
    }

    public func encode(to encoder: any Encoder) throws {
        try unknown.merging(task.jsonFields) { $1 }.encode(to: encoder)
    }

    /// Whether there is no text to keep. Properties alone do not make a draft.
    var isEmpty: Bool { task.firstText == nil }

    /// This content with what `old`, which it replaces, holds for a later version, unless it has a value of its own.
    func keepingUnknownFields(of old: TaskDraftContent) -> TaskDraftContent {
        var result = self
        let own = task.jsonFields
        result.unknown = old.unknown.filter { own[$0.key] == nil }
        return result
    }
}

extension NewTask {
    /// The title, else the beginning of the description or of the first subtask with a text; nil without any text.
    fileprivate var firstText: String? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard title.isEmpty else { return title }
        let text = (fields.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return subtasks?.lazy.compactMap(\.firstText).first }
        let line = String(text.prefix { !$0.isNewline })
        return line.count > 40 ? line.prefix(40) + "…" : line
    }

    /// The fields that are set, by JSON name.
    var jsonFields: [String: JSONValue] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return (try? JSONDecoder().decode([String: JSONValue].self, from: data)) ?? [:]
    }

    /// The Task with exactly these fields; nil when it does not take all of them, at any depth.
    init?(jsonFields: [String: JSONValue]) {
        guard let data = try? JSONEncoder().encode(jsonFields),
              let task = try? JSONDecoder().decode(NewTask.self, from: data),
              task.jsonFields == jsonFields else { return nil }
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

private extension JSONValue {
    /// The value without the nulls in its objects, which mean the same as no field; nil for null itself.
    var withoutNulls: JSONValue? {
        switch self {
        case .null: nil
        case .array(let items): .array(items.map { $0.withoutNulls ?? .null })
        case .object(let fields): .object(fields.compactMapValues(\.withoutNulls))
        case .bool, .integer, .number, .string: self
        }
    }
}
