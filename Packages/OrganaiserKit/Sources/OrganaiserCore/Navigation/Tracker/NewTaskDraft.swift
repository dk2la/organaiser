/// A Task being written into the field of a view or of one of its groups.
public struct NewTaskDraft: Hashable, Sendable {
    /// The text of the empty field.
    public let prompt: String
    /// The group whose `+` opened the field; nil for the view as a whole.
    let group: TaskGroup.ID?
    /// What the Task gets besides its title: the values of the group and the view.
    let fields: TaskFields
    public var title = "" {
        didSet { errorMessage = nil }
    }
    /// Why the Task could not be created, until the user edits the title.
    public internal(set) var errorMessage: String?

    init(prompt: String, group: TaskGroup.ID?, fields: TaskFields) {
        self.prompt = prompt
        self.group = group
        self.fields = fields
    }
}

/// What a Task needs to be in a group.
struct GroupValues {
    var fields = TaskFields()
    /// For the group of the Tasks without a value.
    var clear: [ClearableTaskField] = []
}

extension TaskGroup {
    /// What puts a Task into the group; nil when that is not one value, as in the Today list.
    func values(projects: [Project]) -> GroupValues? {
        guard let value else { return clearedField.map { GroupValues(clear: [$0]) } }
        return fields(for: value, projects: projects).map { GroupValues(fields: $0) }
    }

    // swiftlint:disable:next cyclomatic_complexity
    private func fields(for value: String, projects: [Project]) -> TaskFields? {
        switch property {
        case .project:
            projects.first { $0.id.uuidString == value }.map { TaskFields(projectKey: $0.key) }
        case .status: TaskFields(status: value)
        case .statusCategory: StatusCategory(rawValue: value).map { TaskFields(category: $0) }
        case .priority: Priority(rawValue: value).map { TaskFields(priority: $0) }
        case .deadline: Day(value).map { TaskFields(deadline: $0) }
        case .plannedDate: Day(value).map { TaskFields(plannedDate: $0) }
        // Added to the others: a Task can be in several groups of labels.
        case .label: TaskFields(addLabels: [value])
        case .agent: TaskFields(agent: value)
        case .epic: TaskFields(epic: value)
        case .milestone: TaskFields(milestone: value)
        case .sprint: TaskFields(sprint: value)
        case .parent: TaskFields(parent: value)
        case .estimate, .relation, .created, .completed, .today, .text, nil: nil
        }
    }

    /// The field that the Tasks in the group without a value do not have.
    private var clearedField: ClearableTaskField? {
        switch property {
        case .project: .projectKey
        case .priority: .priority
        case .deadline: .deadline
        case .plannedDate: .plannedDate
        case .label: .labels
        case .agent: .agent
        case .epic: .epic
        case .milestone: .milestone
        case .sprint: .sprint
        case .parent: .parent
        case .status, .statusCategory, .estimate, .relation, .created, .completed, .today, .text, nil: nil
        }
    }

    /// What a new Task gets to appear in the group; nil when it cannot get there: an overdue one makes no sense.
    func newTaskFields(projects: [Project], today: Day) -> TaskFields? {
        guard property == .today else { return values(projects: projects)?.fields }
        return switch value.flatMap(TodayGroup.init(rawValue:)) {
        case .dueToday: TaskFields(deadline: today)
        case .planned: TaskFields(plannedDate: today)
        case .started: TaskFields(category: .started)
        case .overdue, nil: nil
        }
    }
}
