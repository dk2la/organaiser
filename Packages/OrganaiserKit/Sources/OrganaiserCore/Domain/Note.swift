import Foundation

/// Free-form text in the Tracker, written in Markdown, with an optional Project.
/// Notes live in one flat list; Tasks may later be generated from a Note and link back to it.
public struct Note: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var title: String
    /// The text, in Markdown. May be empty.
    public var body: String
    /// The Project the Note belongs to; nil for a Note without a Project.
    public var projectID: Project.ID?
    public var createdAt: Date
    /// When the title, body or Project last changed.
    public var updatedAt: Date
    /// When the Note was moved to Trash; nil while it is not in Trash.
    public var deletedAt: Date?
    /// true when the Note went to Trash because its Project was deleted, so restoring the Project brings it back.
    public var deletedWithProject: Bool?

    public init(
        id: UUID, title: String, body: String = "", projectID: Project.ID? = nil,
        createdAt: Date, updatedAt: Date? = nil, deletedAt: Date? = nil, deletedWithProject: Bool? = nil
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.projectID = projectID
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.deletedAt = deletedAt
        self.deletedWithProject = deletedWithProject
    }

    /// Whether the Note is in Trash.
    public var isInTrash: Bool { deletedAt != nil }
}
