import Foundation

/// A named group of Tasks and Notes. Its Project key (e.g. `ORG`) is the prefix of its Tasks' keys.
public struct Project: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var name: String
    /// Short uppercase letters, unique among Projects (case-insensitive), e.g. `ORG`.
    public var key: String
    public var createdAt: Date

    public init(id: UUID, name: String, key: String, createdAt: Date) {
        self.id = id
        self.name = name
        self.key = key
        self.createdAt = createdAt
    }
}
