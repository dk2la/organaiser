import Foundation

/// A remark on a Task, in Markdown, by the user or an Agent.
///
/// It is a record of its own, so writing one never collides with a change to the Task on another device. The
/// text is only shown: nothing in the app acts on what it says. Its Task may be missing for a while, when the
/// Comment syncs first; it is then in no list.
public struct Comment: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var taskID: Task.ID
    /// Markdown; never empty.
    public var text: String
    /// Who wrote it. An edit by someone else does not change that; the Activity log has it.
    public var actor: Actor
    public var createdAt: Date
    /// When the text was last changed; nil while it is as it was written.
    public var editedAt: Date?
    /// The login of whoever wrote it on GitHub, for a Comment that was read there; its Actor is then the automatic one.
    public var gitHubAuthor: String?

    public init(
        id: UUID, taskID: Task.ID, text: String, actor: Actor, createdAt: Date, editedAt: Date? = nil,
        gitHubAuthor: String? = nil
    ) {
        self.id = id
        self.taskID = taskID
        self.text = text
        self.actor = actor
        self.createdAt = createdAt
        self.editedAt = editedAt
        self.gitHubAuthor = gitHubAuthor
    }

    private static let excerptLength = 60

    /// The start of the text on one line, to name the Comment.
    var excerpt: String {
        // Long enough for the excerpt, so a very long text is not read to its end.
        let words = text.prefix(4 * Self.excerptLength).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard words.count > Self.excerptLength || text.count > 4 * Self.excerptLength else { return words }
        return words.prefix(Self.excerptLength).trimmingCharacters(in: .whitespaces) + "…"
    }

    static func validText(_ text: String) throws(CommandError) -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw .validation(field: "text", message: "A Comment needs a text.") }
        return text
    }
}
