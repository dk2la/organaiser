import OrganaiserCore

/// How a Task's priority shows next to its Task key: the prototype's colored glyph (up, equal, down),
/// and an exclamation mark for Urgent.
/// A Task without a priority shows no mark. Plain data, so it can be tested without rendering.
public struct PriorityMark: Hashable, Sendable {
    public var systemImage: String
    public var color: ColorRole
    public var accessibilityLabel: String

    public init(systemImage: String, color: ColorRole, accessibilityLabel: String) {
        self.systemImage = systemImage
        self.color = color
        self.accessibilityLabel = accessibilityLabel
    }

    /// The mark for `priority`; nil when the Task has no priority.
    public init?(_ priority: Priority?) {
        guard let priority else { return nil }
        let label = "\(priority.name) priority"
        switch priority {
        case .urgent:
            self.init(
                systemImage: "exclamationmark.square.fill", color: .priorityHigh, accessibilityLabel: label)
        case .high: self.init(systemImage: "arrow.up", color: .priorityHigh, accessibilityLabel: label)
        case .medium: self.init(systemImage: "equal", color: .priorityMedium, accessibilityLabel: label)
        case .low: self.init(systemImage: "arrow.down", color: .priorityLow, accessibilityLabel: label)
        }
    }
}
