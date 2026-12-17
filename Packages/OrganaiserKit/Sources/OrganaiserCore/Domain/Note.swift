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

    public init(
        id: UUID, title: String, body: String = "", projectID: Project.ID? = nil,
        createdAt: Date, updatedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.projectID = projectID
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
    }
}
