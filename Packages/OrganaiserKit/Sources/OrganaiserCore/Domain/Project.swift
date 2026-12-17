import Foundation

/// A named group of Tasks and Notes. Its Project key (e.g. `ORG`) is the prefix of its Tasks' keys.
public struct Project: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var name: String
    /// Short uppercase letters, unique among Projects (case-insensitive), e.g. `ORG`.
    public var key: String
    public var createdAt: Date
    /// When the Project was moved to Trash (with its Tasks and Notes); nil while it is not in Trash.
    /// A Project in Trash keeps its Project key: no other Project can take it until it is deleted permanently.
    public var deletedAt: Date?

    public init(id: UUID, name: String, key: String, createdAt: Date, deletedAt: Date? = nil) {
        self.id = id
        self.name = name
        self.key = key
        self.createdAt = createdAt
        self.deletedAt = deletedAt
    }

    /// Whether the Project is in Trash.
    public var isInTrash: Bool { deletedAt != nil }
}
