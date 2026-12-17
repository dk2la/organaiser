import Foundation

/// An entry of a Task's checklist: a small step with no Status and no Task key.
/// A step that grew big can be promoted to its own Task.
public struct ChecklistItem: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var title: String
    /// Whether the step is ticked.
    public var isDone: Bool

    public init(id: UUID, title: String, isDone: Bool = false) {
        self.id = id
        self.title = title
        self.isDone = isDone
    }

    /// The trimmed title, or a validation error when it is empty.
    static func validTitle(_ title: String) throws(CommandError) -> String {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            throw .validation(field: "title", message: "A Checklist item needs a title.")
        }
        return title
    }
}

/// How much of a Task's checklist is ticked, e.g. 2/5.
public struct ChecklistProgress: Hashable, Codable, Sendable, CustomStringConvertible {
    public var done: Int
    public var total: Int

    public init(done: Int, total: Int) {
        self.done = done
        self.total = total
    }

    public var description: String { "\(done)/\(total)" }
}

extension Task {
    /// The Task's Checklist items in order (empty when it has none).
    public var checklistItems: [ChecklistItem] {
        get { checklist ?? [] }
        set { checklist = newValue.isEmpty ? nil : newValue }
    }

    /// Ticked versus all Checklist items; nil when the Task has no checklist.
    public var checklistProgress: ChecklistProgress? {
        guard let checklist, !checklist.isEmpty else { return nil }
        return ChecklistProgress(done: checklist.filter(\.isDone).count, total: checklist.count)
    }
}
