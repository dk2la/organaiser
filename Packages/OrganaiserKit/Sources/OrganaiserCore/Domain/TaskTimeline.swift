import Foundation

/// The Comments on a Task and the changes to it as one story, oldest first.
public struct TaskTimeline: Hashable, Codable, Sendable {
    public var items: [TimelineItem]
    /// How many earlier items are left out.
    public var omitted: Int

    public init(items: [TimelineItem] = [], omitted: Int = 0) {
        self.items = items
        self.omitted = omitted
    }
}

/// A Comment, or a change from the Activity log told from the Task's point of view.
public struct TimelineItem: Identifiable, Hashable, Codable, Sendable {
    public enum Kind: String, Hashable, Codable, Sendable {
        case comment
        case change
    }

    /// The id of the Comment (for `edit_comment`) or of the Activity log entry (for `undo_change`).
    public let id: UUID
    public var kind: Kind
    public var time: Date
    /// Who wrote the Comment or made the change.
    public var actor: Actor
    /// The Markdown of the Comment, or the change in words, e.g. "Moved from “To Do” to “Done”".
    public var text: String
    /// When the Comment was last edited; nil when it was not.
    public var editedAt: Date?
    /// true when `text` is only the start of the Comment.
    public var isShortened: Bool?
    /// The login of whoever wrote the Comment on GitHub; nil for every other item.
    public var gitHubAuthor: String?
}

extension TimelineItem {
    init(_ comment: Comment) {
        self.init(
            id: comment.id, kind: .comment, time: comment.createdAt, actor: comment.actor, text: comment.text,
            editedAt: comment.editedAt, gitHubAuthor: comment.gitHubAuthor)
    }

    /// The item with at most `length` characters of text.
    func shortened(to length: Int) -> TimelineItem {
        guard let end = text.index(text.startIndex, offsetBy: length, limitedBy: text.endIndex), end < text.endIndex
        else { return self }
        var result = self
        result.text = text[..<end] + "…"
        result.isShortened = true
        return result
    }
}

extension TaskTimeline {
    /// What reading a Task gives an Agent: enough to know the story without filling its context.
    private enum Recent {
        static let comments = 20
        static let changes = 30
        static let textLength = 2_000
    }

    /// The latest Comments and the latest changes, counted apart: many small changes push no Comment out.
    func recent() -> TaskTimeline {
        let comments = items.filter { $0.kind == .comment }.suffix(Recent.comments)
        let changes = items.filter { $0.kind == .change }.suffix(Recent.changes)
        let shown = Set((comments + changes).map(\.id))
        return TaskTimeline(
            items: items.filter { shown.contains($0.id) }.map { $0.shortened(to: Recent.textLength) },
            omitted: omitted + items.count - shown.count)
    }

    /// The last `limit` items.
    func latest(_ limit: Int) -> TaskTimeline {
        TaskTimeline(items: items.suffix(limit), omitted: omitted + max(0, items.count - limit))
    }
}
