import OrganaiserCore

extension TaskPropertyIcon {
    /// The icon of a value in a filter, a menu of filters or a group.
    public init(_ icon: PropertyIcon) {
        self = switch icon {
        case .status(let category): .status(StatusMark(category))
        case .priority(let priority): .priority(PriorityGlyph(priority))
        case .label(let color): .labels([color])
        case .sprint(let phase): .symbol(phase.systemImage)
        case .property(let property): TaskPropertyIcon(property)
        }
    }

    private init(_ property: TaskProperty) { // swiftlint:disable:this cyclomatic_complexity
        self = switch property {
        case .status: TaskPropertyIcon(EditableProperty.status)
        case .statusCategory: .symbol("circle.dashed")
        case .priority: TaskPropertyIcon(EditableProperty.priority)
        case .label: TaskPropertyIcon(EditableProperty.labels)
        case .agent: TaskPropertyIcon(EditableProperty.agent)
        case .project: TaskPropertyIcon(EditableProperty.project)
        case .epic: TaskPropertyIcon(EditableProperty.epic)
        case .plannedDate: TaskPropertyIcon(EditableProperty.plannedDate)
        case .deadline: TaskPropertyIcon(EditableProperty.deadline)
        case .milestone: .symbol("diamond")
        case .sprint: TaskPropertyIcon(EditableProperty.sprint)
        case .estimate: .symbol("triangle")
        case .relation: .symbol("arrow.left.arrow.right")
        case .link: .symbol("arrow.triangle.pull")
        case .parent: .symbol("arrow.turn.down.right")
        case .created: .symbol("clock")
        case .completed: .symbol("checkmark.circle")
        case .today: .symbol("star")
        case .text: .symbol("textformat")
        }
    }
}
