/// Human-readable identifier of a Task: a Project key plus a number, e.g. `ORG-12`.
/// Tasks without a Project use the prefix `T`.
public struct TaskKey: Hashable, Codable, Sendable, CustomStringConvertible {
    /// The prefix shared by Tasks without a Project.
    public static let noProjectPrefix = "T"

    public var prefix: String
    public var number: Int

    public init(prefix: String, number: Int) {
        self.prefix = prefix
        self.number = number
    }

    public var description: String { "\(prefix)-\(number)" }
}

extension TaskKey: Comparable {
    /// T-2 comes before T-10.
    public static func < (lhs: TaskKey, rhs: TaskKey) -> Bool {
        (lhs.prefix, lhs.number) < (rhs.prefix, rhs.number)
    }
}

/// The last Task key number handed out for one prefix. Numbers are never reused,
/// so the counter only goes up, even when Tasks are deleted or a creation is undone.
public struct TaskKeyCounter: Hashable, Codable, Sendable {
    public var prefix: String
    public var lastNumber: Int

    public init(prefix: String, lastNumber: Int) {
        self.prefix = prefix
        self.lastNumber = lastNumber
    }
}
