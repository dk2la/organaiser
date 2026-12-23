import Foundation

/// An Agent that has connected to the organizer, by the name it gave: a suggestion for whom a Task is for.
/// It is stored, not kept on the Mac the Agent connects to, so the iPhone suggests it too.
public struct ConnectedAgent: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var name: String
    /// When it connected for the first time.
    public var connectedAt: Date

    public init(id: UUID, name: String, connectedAt: Date) {
        self.id = id
        self.name = name
        self.connectedAt = connectedAt
    }
}
