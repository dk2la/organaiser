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
    /// Whether a Task of the Project closes with its last open subtask.
    public var closesParents: Bool
    /// Whether an open subtask of the Project closes with its parent.
    public var closesSubtasks: Bool

    public init(
        id: UUID, name: String, key: String, createdAt: Date, deletedAt: Date? = nil, closesParents: Bool = false,
        closesSubtasks: Bool = false
    ) {
        self.id = id
        self.name = name
        self.key = key
        self.createdAt = createdAt
        self.deletedAt = deletedAt
        self.closesParents = closesParents
        self.closesSubtasks = closesSubtasks
    }

    /// A setting that the record does not have, because an earlier version saved it, is off.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        key = try container.decode(String.self, forKey: .key)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        deletedAt = try container.decodeIfPresent(Date.self, forKey: .deletedAt)
        closesParents = try container.decodeIfPresent(Bool.self, forKey: .closesParents) ?? false
        closesSubtasks = try container.decodeIfPresent(Bool.self, forKey: .closesSubtasks) ?? false
    }

    /// Whether the Project is in Trash.
    public var isInTrash: Bool { deletedAt != nil }
}
