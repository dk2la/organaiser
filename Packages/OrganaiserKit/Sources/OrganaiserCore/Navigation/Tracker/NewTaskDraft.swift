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
        switch property {
        case .project:
            guard let value else { return GroupValues(clear: [.projectKey]) }
            return projects.first { $0.id.uuidString == value }
                .map { GroupValues(fields: TaskFields(projectKey: $0.key)) }
        case .status:
            return value.map { GroupValues(fields: TaskFields(status: $0)) }
        case .statusCategory:
            return value.flatMap(StatusCategory.init(rawValue:)).map { GroupValues(fields: TaskFields(category: $0)) }
        case .priority:
            guard let value else { return GroupValues(clear: [.priority]) }
            return Priority(rawValue: value).map { GroupValues(fields: TaskFields(priority: $0)) }
        case .deadline:
            guard let value else { return GroupValues(clear: [.deadline]) }
            return Day(value).map { GroupValues(fields: TaskFields(deadline: $0)) }
        case .plannedDate:
            guard let value else { return GroupValues(clear: [.plannedDate]) }
            return Day(value).map { GroupValues(fields: TaskFields(plannedDate: $0)) }
        case .created, .completed, .today, .text, nil:
            return nil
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
