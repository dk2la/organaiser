import Foundation

/// The board column a Task is in. Each Project has its own set of Statuses, and so do the Tasks without a
/// Project. A set is ordered by category and then by position, and its names are unique within it.
public struct Status: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    /// The Project whose set the Status belongs to; nil for the set of Tasks without a Project.
    /// Statuses written before Projects had their own ones have none.
    public let projectID: Project.ID?
    public var name: String
    /// Sort order within the category, ascending. Only the order counts: there can be gaps.
    public var position: Int
    /// What the Status means to the app.
    public var category: StatusCategory

    public init(
        id: UUID, name: String, position: Int, category: StatusCategory, projectID: Project.ID? = nil
    ) {
        self.id = id
        self.projectID = projectID
        self.name = name
        self.position = position
        self.category = category
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, position, category, projectID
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
        projectID = try container.decodeIfPresent(UUID.self, forKey: .projectID)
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

    /// The Statuses a new set starts with: `defaults`, for a Project with ids derived from its id.
    static func defaults(of projectID: Project.ID?) -> [Status] {
        guard let projectID else { return defaults }
        return defaults.map { $0.copied(to: projectID) }
    }

    /// The default Status of `category` for the set of `projectID` with an id that no Status in `statuses` has
    /// and a name that none in the set has.
    /// It depends on `statuses` only, so two devices with the same Statuses add the same one.
    static func defaultStatus(
        in category: StatusCategory, of projectID: Project.ID?, besides statuses: [Status.ID: Status]
    ) -> Status {
        // `defaults` has one Status in every category.
        // swiftlint:disable:next force_unwrapping
        let standard = defaults.first { $0.category == category }!
        let names = statuses.values.filter { $0.projectID == projectID }.map(\.name)
        // The standard one may still exist in another category: a user can recategorize it.
        func id(_ number: Int) -> Status.ID {
            projectID.map { copyID(of: fixedID(number), in: $0) } ?? fixedID(number)
        }
        let number = (defaults.firstIndex(of: standard) ?? 0) + 1
        var free = projectID.map { copyID(of: standard.id, in: $0) } ?? standard.id
        var step = 0
        while statuses[free] != nil {
            step += 1
            free = id(number + 100 * step)
        }
        return Status(
            id: free, name: freeName(like: standard.name, besides: names), position: standard.position,
            category: category, projectID: projectID)
    }

    /// `name`, or the first of `name 2`, `name 3`, … that is not in `names` (case-insensitive).
    static func freeName(like name: String, besides names: [String]) -> String {
        let taken = Set(names.map { $0.lowercased() })
        var free = name
        var number = 2
        while taken.contains(free.lowercased()) {
            free = "\(name) \(number)"
            number += 1
        }
        return free
    }

    /// Whether the app added the Status, in this version or an earlier one (On Hold), not a user: a default
    /// Status or a copy of one in the set of a Project. Also when it was changed since.
    var isDefault: Bool { id.isDerived || id.uuidString.hasPrefix(Self.fixedIDPrefix) }

    private static let fixedIDPrefix = "00000000-0000-0000-0000-"

    private static func fixedID(_ number: Int) -> UUID {
        // swiftlint:disable:next force_unwrapping
        UUID(uuidString: fixedIDPrefix + String(format: "%012d", number))!
    }
}

// MARK: - Sets

extension Status {
    /// The id of the copy of the Status `original` in the set of a Project: the same on every device.
    public static func copyID(of original: Status.ID, in projectID: Project.ID) -> Status.ID {
        UUID(derivedFrom: [projectID, original])
    }

    /// The copy of this Status in the set of a Project.
    func copied(to projectID: Project.ID) -> Status {
        Status(
            id: Self.copyID(of: id, in: projectID), name: name, position: position, category: category,
            projectID: projectID)
    }
}

extension [Status] {
    /// The Status of this set (in board order) that a Task in `status` of another set gets: the one with the
    /// same name and category, otherwise the first one of the category.
    public func counterpart(of status: Status) -> Status? {
        let siblings = filter { $0.category == status.category }
        return siblings.first { $0.name.caseInsensitiveCompare(status.name) == .orderedSame } ?? siblings.first
    }
}
