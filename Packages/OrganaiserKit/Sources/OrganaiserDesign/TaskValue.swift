import OrganaiserCore

/// How close a Deadline is, compared by day.
public enum DeadlineUrgency: Hashable, Sendable {
    case overdue
    case today
    /// Within the next `daysInWeek` days.
    case withinWeek
    /// Further away, or the Task is closed.
    case later

    static let daysInWeek = 7

    /// - Parameter isClosed: a completed or canceled Task is never marked.
    public init(deadline: Day, today: Day, isClosed: Bool) {
        if isClosed {
            self = .later
        } else if deadline < today {
            self = .overdue
        } else if deadline == today {
            self = .today
        } else if deadline <= today.adding(days: Self.daysInWeek) {
            self = .withinWeek
        } else {
            self = .later
        }
    }

    public var color: ColorRole {
        switch self {
        case .overdue, .today: .trackerDateDue
        case .withinWeek: .trackerDateSoon
        case .later: .trackerTextSecondary
        }
    }

    public var systemImage: String {
        switch self {
        case .overdue: "calendar.badge.exclamationmark"
        case .today, .withinWeek: "calendar.badge.clock"
        case .later: "calendar"
        }
    }
}

/// One property of a Task as a small value without a caption: an icon and a short text. Only properties
/// that are set have one. Plain data; `TaskValueLabel` shows it.
public struct TaskValue: Hashable, Sendable {
    /// The properties in the order rows and cards show them. A property gets its value with a factory
    /// next to `deadline`; labels, epics, subtasks and estimates have none yet.
    public enum Kind: Int, Hashable, Sendable, Comparable {
        case label, epic, subtasks, estimate, planned, deadline

        public static func < (lhs: Kind, rhs: Kind) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public var kind: Kind
    public var text: String
    public var systemImage: String
    public var color: ColorRole
    /// The value in the middle of VoiceOver's sentence, such as "deadline tomorrow".
    public var spoken: String

    public init(
        kind: Kind, text: String, systemImage: String, color: ColorRole = .trackerTextSecondary, spoken: String
    ) {
        self.kind = kind
        self.text = text
        self.systemImage = systemImage
        self.color = color
        self.spoken = spoken
    }

    /// The Deadline, colored by its urgency; nil when it is not set.
    public static func deadline(_ day: Day?, isClosed: Bool, on days: RelativeDays) -> TaskValue? {
        guard let day else { return nil }
        let urgency = DeadlineUrgency(deadline: day, today: days.today, isClosed: isClosed)
        let spoken = "deadline \(days.spoken(day))"
        return TaskValue(
            kind: .deadline, text: days.short(day), systemImage: urgency.systemImage, color: urgency.color,
            spoken: urgency == .overdue ? "overdue, \(spoken)" : spoken)
    }

    /// The Planned date, always gray; nil when it is not set or the Task is closed.
    public static func planned(_ day: Day?, isClosed: Bool, on days: RelativeDays) -> TaskValue? {
        guard let day, !isClosed else { return nil }
        return TaskValue(
            kind: .planned, text: days.short(day), systemImage: "sun.max", spoken: "planned for \(days.spoken(day))")
    }
}
