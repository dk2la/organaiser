import OrganaiserCore

/// The icon of a property or of one of its values. `TaskPropertyIconView` draws it.
public enum TaskPropertyIcon: Hashable, Sendable {
    case status(StatusMark)
    case priority(PriorityGlyph)
    /// An SF Symbol.
    case symbol(String)

    /// The icon of an entry in a property menu.
    /// - Parameter statuses: every Status of the menu, for the icon of a Started one.
    public init(_ choice: PropertyChoice, statuses: [Status] = []) {
        self = switch choice {
        case .status(let status): .status(StatusMark(status, in: statuses))
        case .category(let category): .status(StatusMark(category))
        case .priority(let priority): .priority(PriorityGlyph(priority))
        case .project(nil): .symbol("tray")
        case .project: .symbol("folder")
        case .day(nil): .symbol("xmark")
        case .day: .symbol("calendar")
        case .property(let property): TaskPropertyIcon(property)
        case .schedule: .symbol("clock")
        }
    }

    /// The icon of the property itself, whatever its value.
    public init(_ property: EditableProperty) {
        self = switch property {
        case .status: .status(StatusMark(.unstarted))
        case .priority: .priority(.noPriority)
        case .project: .symbol("folder")
        case .plannedDate: .symbol("sun.max")
        case .deadline: .symbol("calendar")
        }
    }
}

/// A property of the open Task as an icon and its value, without a caption. Plain data.
public struct TaskPropertyContent: Hashable, Sendable {
    public var icon: TaskPropertyIcon
    public var text: String
    public var color: ColorRole
    /// The property and its value, for VoiceOver.
    public var spoken: String

    /// nil when the property is not set.
    /// - Parameter statuses: the Statuses of the Task's set, for the icon of a Started one.
    public init?(
        _ property: EditableProperty, of details: TaskDetails, in statuses: [Status], project: Project?,
        on days: RelativeDays
    ) {
        let task = details.task
        icon = TaskPropertyIcon(property)
        color = .text
        var value: String?
        switch property {
        case .status:
            icon = .status(StatusMark(details.status, in: statuses))
            text = details.status.name
        case .priority:
            guard let priority = task.priority else { return nil }
            icon = .priority(PriorityGlyph(priority))
            text = priority.name
        case .project:
            guard let project else { return nil }
            text = project.name
        case .plannedDate:
            guard let day = task.plannedDate else { return nil }
            text = days.short(day)
            value = days.spoken(day)
        case .deadline:
            guard let day = task.deadline else { return nil }
            let urgency = DeadlineUrgency(
                deadline: day, today: days.today, isClosed: details.status.category.isClosed)
            icon = .symbol(urgency.systemImage)
            text = days.short(day)
            value = days.spoken(day)
            if urgency != .later { color = urgency.color }
        }
        spoken = "\(property.name): \(value ?? text)"
    }
}
