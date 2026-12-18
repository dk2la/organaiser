import Foundation

/// The board column a Task is in. Statuses are one global ordered set.
public struct Status: Identifiable, Hashable, Codable, Sendable {
    /// The rules a Status carries besides its name.
    public enum Role: String, Hashable, Codable, Sendable {
        /// The initial Status; new Tasks land here. Renamable, not deletable.
        case backlog
        /// The completion Status. Renamable, not deletable.
        case done
    }

    public let id: UUID
    public var name: String
    /// Sort order on the board, ascending.
    public var position: Int
    public var role: Role?

    public init(id: UUID, name: String, position: Int, role: Role? = nil) {
        self.id = id
        self.name = name
        self.position = position
        self.role = role
    }
}

extension Status {
    /// The Statuses a new organizer starts with: Backlog → To Do → In Progress → On Hold → Done.
    ///
    /// Their IDs are fixed, so two devices that both start empty create the same records
    /// instead of duplicate columns once they sync.
    public static let defaults: [Status] = [
        Status(id: fixedID(1), name: "Backlog", position: 0, role: .backlog),
        Status(id: fixedID(2), name: "To Do", position: 1),
        Status(id: fixedID(3), name: "In Progress", position: 2),
        Status(id: fixedID(4), name: "On Hold", position: 3),
        Status(id: fixedID(5), name: "Done", position: 4, role: .done)
    ]

    private static func fixedID(_ number: Int) -> UUID {
        // swiftlint:disable:next force_unwrapping
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", number))!
    }
}
