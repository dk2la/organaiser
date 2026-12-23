/// How much a Task matters. A Task without a priority has none (`Task.priority == nil`).
public enum Priority: String, Hashable, Codable, Sendable, CaseIterable, Comparable {
    case low
    case medium
    case high
    case urgent

    /// The name shown to the user: "Low", "Medium", "High", "Urgent".
    public var name: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    public static func < (lhs: Priority, rhs: Priority) -> Bool {
        allCases.firstIndex(of: lhs) ?? 0 < allCases.firstIndex(of: rhs) ?? 0
    }
}

extension Priority: ArgumentSchemaProviding {}
