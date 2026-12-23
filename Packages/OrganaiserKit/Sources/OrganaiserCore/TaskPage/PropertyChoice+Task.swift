/// What choosing a value in a property menu means for a Task: on its page, in the list and on the board.
extension PropertyChoice {
    /// What sets the property to the choice; nil for one that is not a value.
    func change(of property: EditableProperty) -> GroupValues? { // swiftlint:disable:this cyclomatic_complexity
        switch self {
        case .status(let status): GroupValues(fields: TaskFields(status: status.id.uuidString))
        case .category(let category): GroupValues(fields: TaskFields(category: category))
        case .priority(let priority): Self.values(priority.map { TaskFields(priority: $0) }, or: .priority)
        case .estimate(let value): Self.values(value.map { TaskFields(estimate: $0.points) }, or: .estimate)
        case .label(let label, let isOn):
            GroupValues(fields: isOn
                ? TaskFields(addLabels: [label.id.uuidString]) : TaskFields(removeLabels: [label.id.uuidString]))
        case .agent(let agent): Self.values(agent.map { TaskFields(agent: $0) }, or: .agent)
        case .project(let project): Self.values(project.map { TaskFields(projectKey: $0.key) }, or: .projectKey)
        case .epic(let epic?): GroupValues(fields: TaskFields(epic: epic.id.uuidString), clear: [.milestone])
        case .epic(nil): GroupValues(clear: [.epic])
        case .milestone(let milestone): GroupValues(fields: TaskFields(milestone: milestone.id.uuidString))
        case .sprint(let sprint): Self.values(sprint.map { TaskFields(sprint: $0.id.uuidString) }, or: .sprint)
        case .day(let day):
            Self.values(
                day.map { property == .deadline ? TaskFields(deadline: $0) : TaskFields(plannedDate: $0) },
                or: property == .deadline ? .deadline : .plannedDate)
        default: nil
        }
    }

    /// Whether `task`, as a query returns it, has the choice for its `property` already. Then there is nothing to change.
    func isValue(of property: EditableProperty, in task: Task) -> Bool { // swiftlint:disable:this cyclomatic_complexity
        switch self {
        case .status(let status): task.statusID == status.id
        case .category: false  // The command leaves the ones in the category alone.
        case .priority(let priority): task.priority == priority
        case .estimate(let value): task.estimate == value?.points
        case .project(let project): task.projectID == project?.id
        // The menu stays open, so the Task may have changed since.
        case .label, .newLabel: false
        case .agent(let agent): task.agent == agent
        case .epic(let epic): task.epicID == epic?.id && task.milestoneID == nil
        case .milestone(let milestone): task.milestoneID == milestone.id
        case .sprint(let sprint): task.sprintID == sprint?.id
        case .day(let day): (property == .deadline ? task.deadline : task.plannedDate) == day
        default: true
        }
    }

    /// The fields, or without them what clears `field`.
    private static func values(_ fields: TaskFields?, or field: ClearableTaskField) -> GroupValues {
        fields.map { GroupValues(fields: $0) } ?? GroupValues(clear: [field])
    }
}
