/// The fixed meaning of a Status, whatever its name. The cases are in the order the categories always have.
public enum StatusCategory: String, Hashable, Codable, Sendable, CaseIterable, Comparable {
    /// Not yet taken into work. New Tasks land in the first Status of this category.
    case backlog
    case unstarted
    case started
    case completed
    case canceled

    /// The name shown to the user: "Backlog", "Unstarted", "Started", "Completed", "Canceled".
    public var name: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    /// Whether nothing is left to do for a Task in this category: it is completed or canceled.
    public var isClosed: Bool { self == .completed || self == .canceled }

    public static func < (lhs: StatusCategory, rhs: StatusCategory) -> Bool {
        allCases.firstIndex(of: lhs) ?? 0 < allCases.firstIndex(of: rhs) ?? 0
    }
}

extension StatusCategory: ArgumentSchemaProviding {}
