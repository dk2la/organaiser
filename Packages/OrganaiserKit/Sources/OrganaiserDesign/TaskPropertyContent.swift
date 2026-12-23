import OrganaiserCore

/// The icon of a property or of one of its values. `TaskPropertyIconView` draws it.
public enum TaskPropertyIcon: Hashable, Sendable {
    case status(StatusMark)
    case priority(PriorityGlyph)
    /// Dots in the colors of labels.
    case labels([LabelColor])
    /// A ring filled clockwise from the top by a share between 0 and 1.
    case progress(Double)
    /// An SF Symbol.
    case symbol(String)

    /// The icon of an entry in a property menu.
    /// - Parameter statuses: every Status of the menu, for the icon of a Started one.
    public init(_ choice: PropertyChoice, statuses: [Status] = []) { // swiftlint:disable:this cyclomatic_complexity
        self = switch choice {
        case .status(let status): .status(StatusMark(status, in: statuses))
        case .category(let category): .status(StatusMark(category))
        case .priority(let priority): .priority(PriorityGlyph(priority))
        case .estimate(nil): .symbol("xmark")
        case .estimate: TaskPropertyIcon(.estimate)
        case .label(let label, _): .labels([label.color])
        case .newLabel(let label): .labels([label.color])
        case .agent(nil): .symbol("xmark")
        case .agent: TaskPropertyIcon(.agent)
        case .project(nil): .symbol("tray")
        case .project: .symbol("folder")
        case .epic(nil): .symbol("xmark")
        case .epic: TaskPropertyIcon(.epic)
        case .milestone: .symbol("diamond")
        case .sprint(nil): .symbol("xmark")
        case .sprint(let sprint?): .symbol(sprint.phase.systemImage)
        case .day(nil): .symbol("xmark")
        case .day: .symbol("calendar")
        case .property(let property): TaskPropertyIcon(property)
        case .schedule: .symbol("clock")
        case .subtask, .connection(.parent): .symbol("arrow.turn.down.right")
        case .relations: .symbol(TaskRelation.Kind.related.systemImage)
        case .connection(let connection): .symbol((connection.relation ?? .related).systemImage)
        case .task(nil): .symbol("xmark")
        case .task(let task?): .status(StatusMark(task.status, in: statuses))
        }
    }

    /// The icon of the property itself, whatever its value.
    public init(_ property: EditableProperty) {
        self = switch property {
        case .status: .status(StatusMark(.unstarted))
        case .priority: .priority(.noPriority)
        case .estimate: .symbol("triangle")
        case .labels: .symbol("tag")
        case .agent: .symbol("sparkles")
        case .project: .symbol("folder")
        case .epic: .symbol("square.stack.3d.up")
        case .sprint: .symbol(SprintPhase.current.systemImage)
        case .plannedDate: .symbol("sun.max")
        case .deadline: .symbol("calendar")
        }
    }
}

/// A property of the open Task, or of one being written, as an icon and its value, without a caption. Plain data.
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
        self.init(property, of: TaskPropertyValues(details, project: project), in: statuses, on: days)
    }

    // swiftlint:disable:next cyclomatic_complexity
    public init?(
        _ property: EditableProperty, of values: TaskPropertyValues, in statuses: [Status], on days: RelativeDays
    ) {
        icon = TaskPropertyIcon(property)
        color = .text
        var value: String?
        switch property {
        case .status:
            icon = .status(StatusMark(values.status, in: statuses))
            text = values.status.name
        case .priority:
            guard let priority = values.priority else { return nil }
            icon = .priority(PriorityGlyph(priority))
            text = priority.name
        case .estimate:
            guard let estimate = values.estimate else { return nil }
            text = estimate.inWords
        case .labels:
            guard let first = values.labels.first else { return nil }
            icon = .labels(values.labels.map(\.color))
            text = values.labels.count == 1 ? first.name : "\(values.labels.count) labels"
            value = values.labels.map(\.name).joined(separator: ", ")
        case .agent:
            guard let agent = values.agent else { return nil }
            text = agent
        case .project:
            guard let project = values.project else { return nil }
            text = project.name
        case .epic:
            guard let epic = values.epic else { return nil }
            text = ([epic.name] + (values.milestone.map { [$0.name] } ?? [])).joined(separator: " › ")
            value = values.milestone.map { "\(epic.name), milestone \($0.name)" }
        case .sprint:
            guard let sprint = values.sprint else { return nil }
            icon = .symbol(sprint.phase.systemImage)
            text = sprint.name
            value = "\(sprint.name), \(sprint.dates(in: days.locale))"
        case .plannedDate:
            guard let day = values.plannedDate else { return nil }
            text = days.short(day)
            value = days.spoken(day)
        case .deadline:
            guard let day = values.deadline else { return nil }
            let urgency = DeadlineUrgency(
                deadline: day, today: days.today, isClosed: values.status.category.isClosed)
            icon = .symbol(urgency.systemImage)
            text = days.short(day)
            value = days.spoken(day)
            if urgency != .later { color = urgency.color }
        }
        spoken = "\(property.name): \(value ?? text)"
    }
}
