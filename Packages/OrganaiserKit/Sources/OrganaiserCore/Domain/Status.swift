import Foundation

/// The board column a Task is in. Statuses are one shared set, ordered by category and then by position.
public struct Status: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var name: String
    /// Sort order within the category, ascending. Only the order counts: there can be gaps.
    public var position: Int
    /// What the Status means to the app.
    public var category: StatusCategory

    public init(id: UUID, name: String, position: Int, category: StatusCategory) {
        self.id = id
        self.name = name
        self.position = position
        self.category = category
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, position, category
    }
}

// MARK: - Data from before Status categories

extension Status {
    /// The field an earlier version wrote instead of a category: `backlog`, `done` or nothing.
    /// It is only read, never written.
    private enum OldCodingKeys: String, CodingKey {
        case role
    }

    /// A Status without a category was written by an earlier version. Its category follows from the record
    /// alone, so every device works out the same one without saving anything, for stored records, records that
    /// arrive later and records in the Activity log.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        position = try container.decode(Int.self, forKey: .position)
        if let category = try container.decodeIfPresent(StatusCategory.self, forKey: .category) {
            self.category = category
            return
        }
        let role = try decoder.container(keyedBy: OldCodingKeys.self).decodeIfPresent(String.self, forKey: .role)
        category = switch role {
        case "backlog": .backlog
        case "done": .completed
        default: id == Self.fixedID(2) ? .unstarted : .started
        }
    }
}

// MARK: - Defaults

extension Status {
    /// The Statuses a new organizer starts with, one in each category:
    /// Backlog → To Do → In Progress → Done → Canceled.
    ///
    /// Their IDs are fixed, so two devices that both start empty create the same records
    /// instead of duplicate columns once they sync. 4 was On Hold, a default of earlier versions.
    public static let defaults: [Status] = [
        Status(id: fixedID(1), name: "Backlog", position: 0, category: .backlog),
        Status(id: fixedID(2), name: "To Do", position: 1, category: .unstarted),
        Status(id: fixedID(3), name: "In Progress", position: 2, category: .started),
        Status(id: fixedID(5), name: "Done", position: 4, category: .completed),
        Status(id: fixedID(6), name: "Canceled", position: 5, category: .canceled)
    ]

    /// The default Status of `category` with an id and a name that no Status in `statuses` has.
    /// It depends on `statuses` only, so two devices with the same Statuses add the same one.
    static func defaultStatus(in category: StatusCategory, besides statuses: [Status.ID: Status]) -> Status {
        // `defaults` has one Status in every category.
        // swiftlint:disable:next force_unwrapping
        let standard = defaults.first { $0.category == category }!
        let names = Set(statuses.values.map { $0.name.lowercased() })
        var name = standard.name
        var number = 2
        while names.contains(name.lowercased()) {
            name = "\(standard.name) \(number)"
            number += 1
        }
        // The standard one may still exist in another category: a user can recategorize it.
        var id = standard.id
        var step = 0
        while statuses[id] != nil {
            step += 1
            id = fixedID((defaults.firstIndex(of: standard) ?? 0) + 1 + 100 * step)
        }
        return Status(id: id, name: name, position: standard.position, category: category)
    }

    /// Whether the app added the Status, in this version or an earlier one (On Hold), not a user:
    /// also when it was changed since.
    var isDefault: Bool { id.uuidString.hasPrefix(Self.fixedIDPrefix) }

    private static let fixedIDPrefix = "00000000-0000-0000-0000-"

    private static func fixedID(_ number: Int) -> UUID {
        // swiftlint:disable:next force_unwrapping
        UUID(uuidString: fixedIDPrefix + String(format: "%012d", number))!
    }
}
