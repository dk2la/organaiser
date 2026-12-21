import OrganaiserCore

/// Where a Task's Deadline stands against today.
public enum DeadlineState: Hashable, Sendable {
    /// The Deadline day has passed.
    case overdue
    /// The Deadline is today or within `DeadlineMark.deadlineSoonDays` days.
    case dueSoon
    /// The Deadline is further away, or the Task is done.
    case later

    /// The state of a Task with `deadline` on `today`; nil when there is no Deadline. Uses the board's
    /// `DeadlineMark`, so the boundaries are the same everywhere; a done Task is never marked.
    public init?(deadline: Day?, today: Day, isDone: Bool) {
        guard deadline != nil else { return nil }
        switch DeadlineMark.mark(deadline: deadline, today: today, isDone: isDone) {
        case .overdue: self = .overdue
        case .deadlineSoon: self = .dueSoon
        case nil: self = .later
        }
    }

    public var pillStyle: PillStyle {
        switch self {
        case .overdue: .overdue
        case .dueSoon: .dueSoon
        case .later: .neutral
        }
    }
}

/// One pill on a Task card: its text, style and optional SF Symbol. Plain data.
public struct TaskPill: Hashable, Sendable {
    public var text: String
    public var style: PillStyle
    public var systemImage: String?
    /// What VoiceOver reads when the text alone is too short; nil reads the text.
    public var accessibilityLabel: String?

    public init(text: String, style: PillStyle, systemImage: String? = nil, accessibilityLabel: String? = nil) {
        self.text = text
        self.style = style
        self.systemImage = systemImage
        self.accessibilityLabel = accessibilityLabel
    }

    /// The Deadline pill: red "Overdue · Sun, Dec 13", orange "Deadline Tomorrow", neutral "Deadline Thu,
    /// Dec 17"; nil without a Deadline.
    public static func deadline(_ deadline: Day?, isDone: Bool, on days: RelativeDays) -> TaskPill? {
        guard let deadline, let state = DeadlineState(deadline: deadline, today: days.today, isDone: isDone) else {
            return nil
        }
        let text = switch state {
        case .overdue: "Overdue · \(days.date(deadline))"
        case .dueSoon: "Deadline \(days.relative(deadline))"
        case .later: "Deadline \(days.date(deadline))"
        }
        return TaskPill(text: text, style: state.pillStyle)
    }

    /// The blue Planned date pill, e.g. "Planned Tomorrow"; nil when not planned or the Task is done.
    public static func planned(_ plannedDate: Day?, isDone: Bool, on days: RelativeDays) -> TaskPill? {
        guard let plannedDate, !isDone else { return nil }
        return TaskPill(text: "Planned \(days.relative(plannedDate))", style: .planned)
    }

    /// The Status as a pill: neutral, green for the Done Status.
    public static func status(_ status: Status) -> TaskPill {
        TaskPill(text: status.name, style: status.role == .done ? .success : .neutral)
    }

    /// The Project as a neutral pill with its name; "Untriaged" for a Task without a Project.
    /// Projects have no color of their own, so the pill is neutral either way.
    public static func project(_ project: Project?) -> TaskPill {
        guard let project else { return TaskPill(text: "Untriaged", style: .neutral) }
        return TaskPill(text: project.name, style: .neutral, systemImage: "folder")
    }

    /// Checklist progress, e.g. "2/3".
    public static func checklist(_ progress: ChecklistProgress) -> TaskPill {
        TaskPill(
            text: "\(progress.done)/\(progress.total)",
            style: .neutral,
            systemImage: "checklist",
            accessibilityLabel: "Checklist \(progress.done) of \(progress.total) done"
        )
    }

    /// The Task is scheduled in the Calendar.
    public static let scheduled = TaskPill(text: "Scheduled", style: .neutral, systemImage: "calendar")
}
