import OrganaiserCore

/// Where a Task's Deadline stands against today.
public enum DeadlineState: Hashable, Sendable {
    /// The Deadline day has passed.
    case overdue
    /// The Deadline is today or within `DeadlineMark.deadlineSoonDays` days.
    case dueSoon
    /// The Deadline is further away, or the Task is completed or canceled.
    case later

    /// The state of a Task with `deadline` on `today`; nil when there is no Deadline. Uses the board's
    /// `DeadlineMark`, so the boundaries are the same everywhere; a closed Task is never marked.
    public init?(deadline: Day?, today: Day, isClosed: Bool) {
        guard deadline != nil else { return nil }
        switch DeadlineMark.mark(deadline: deadline, today: today, isClosed: isClosed) {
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

/// The pills on a Task card and the Task detail.
public extension PillContent {
    /// The Deadline pill: red "Overdue · Sun, Dec 13", orange "Deadline Tomorrow", neutral "Deadline Thu,
    /// Dec 17"; nil without a Deadline.
    static func deadline(_ deadline: Day?, isClosed: Bool, on days: RelativeDays) -> PillContent? {
        guard let deadline, let state = DeadlineState(deadline: deadline, today: days.today, isClosed: isClosed) else {
            return nil
        }
        let text = switch state {
        case .overdue: "Overdue · \(days.date(deadline))"
        case .dueSoon: "Deadline \(days.relative(deadline))"
        case .later: "Deadline \(days.date(deadline))"
        }
        return PillContent(text: text, style: state.pillStyle)
    }

    /// The blue Planned date pill, e.g. "Planned Tomorrow"; nil when not planned or the Task is closed.
    static func planned(_ plannedDate: Day?, isClosed: Bool, on days: RelativeDays) -> PillContent? {
        guard let plannedDate, !isClosed else { return nil }
        return PillContent(text: "Planned \(days.relative(plannedDate))", style: .planned)
    }

    /// The Status as a pill: neutral, green in the category Completed.
    static func status(_ status: Status) -> PillContent {
        PillContent(text: status.name, style: status.category == .completed ? .success : .neutral)
    }

    /// The Project as a neutral pill with its name; "Untriaged" for a Task without a Project.
    /// Projects have no color of their own, so the pill is neutral either way.
    static func project(_ project: Project?) -> PillContent {
        guard let project else { return PillContent(text: "Untriaged", style: .neutral) }
        return PillContent(text: project.name, style: .neutral, systemImage: "folder")
    }

    /// Checklist progress, e.g. "2/3".
    static func checklist(_ progress: ChecklistProgress) -> PillContent {
        PillContent(
            text: "\(progress.done)/\(progress.total)",
            style: .neutral,
            systemImage: "checklist",
            accessibilityLabel: "Checklist \(progress.done) of \(progress.total) done"
        )
    }

    /// The Task is scheduled in the Calendar.
    static let scheduled = PillContent(text: "Scheduled", style: .neutral, systemImage: "calendar")
}
