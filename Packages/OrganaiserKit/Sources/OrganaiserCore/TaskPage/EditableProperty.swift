/// A property of a Task the user sets from a menu, in the order the Task page lists them.
///
/// To add one: its case here, its line in the switches of this file and of `TaskPageModel+Properties.swift`, a
/// `PropertyMenuModel` factory for its values, and its icon in `TaskPropertyContent` (OrganaiserDesign).
/// Agent, estimate and labels go after `priority`; epic, milestone and sprint after `project`.
public enum EditableProperty: String, Hashable, Sendable, CaseIterable, Identifiable {
    case status
    case priority
    case project
    case plannedDate
    case deadline

    public var id: Self { self }

    /// The same property in views and filters, which also has its name.
    public var taskProperty: TaskProperty {
        switch self {
        case .status: .status
        case .priority: .priority
        case .project: .project
        case .plannedDate: .plannedDate
        case .deadline: .deadline
        }
    }

    public var name: String { taskProperty.definition.name }

    /// The action that opens its menu, with its title and shortcut.
    public var action: AppAction {
        switch self {
        case .status: .changeStatus
        case .priority: .setPriority
        case .project: .moveToProject
        case .plannedDate: .setPlannedDate
        case .deadline: .setDeadline
        }
    }

    func isSet(in task: Task) -> Bool {
        switch self {
        case .status: true
        case .priority: task.priority != nil
        case .project: task.projectID != nil
        case .plannedDate: task.plannedDate != nil
        case .deadline: task.deadline != nil
        }
    }
}
