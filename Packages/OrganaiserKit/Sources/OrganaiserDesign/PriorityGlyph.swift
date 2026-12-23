import OrganaiserCore

/// How a priority shows as an icon in the Tracker. Plain data; `PriorityIcon` draws it.
public enum PriorityGlyph: Hashable, Sendable, CaseIterable {
    case noPriority, low, medium, high, urgent

    public enum Shape: Hashable, Sendable {
        /// Three dashes.
        case dashes
        /// Three rising bars, the first `filled` of them solid.
        case bars(filled: Int)
        /// A solid square with an exclamation mark cut out.
        case exclamationMark
    }

    /// The glyph for a Task's priority; `noPriority` for nil. Rows and cards leave that one out.
    public init(_ priority: Priority?) {
        switch priority {
        case nil: self = .noPriority
        case .low: self = .low
        case .medium: self = .medium
        case .high: self = .high
        case .urgent: self = .urgent
        }
    }

    public var shape: Shape {
        switch self {
        case .noPriority: .dashes
        case .low: .bars(filled: 1)
        case .medium: .bars(filled: 2)
        case .high: .bars(filled: 3)
        case .urgent: .exclamationMark
        }
    }

    public var color: ColorRole { self == .urgent ? .trackerPriorityUrgent : .trackerPriority }

    /// "High priority", also what VoiceOver reads.
    public var name: String {
        switch self {
        case .noPriority: "No priority"
        case .low: "Low priority"
        case .medium: "Medium priority"
        case .high: "High priority"
        case .urgent: "Urgent priority"
        }
    }
}
