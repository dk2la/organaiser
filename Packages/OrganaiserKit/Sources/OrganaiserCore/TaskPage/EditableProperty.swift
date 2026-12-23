/// A property of a Task the user sets from a menu, in the order the Task page lists them.
///
/// To add one: its case here and what the compiler then asks for: its value in `TaskPropertyValues`, a
/// `PropertyMenuModel` factory, saving it in `TaskPageModel+Properties.swift`, writing it in `NewTaskModel`
/// (NewTaskModel+Properties.swift), and its icon in `TaskPropertyContent` (OrganaiserDesign).
public enum EditableProperty: String, Hashable, Sendable, CaseIterable, Identifiable {
    case status
    case priority
    /// Only for Tasks of a Project that uses estimates.
    case estimate
    case labels
    case agent
    case project
    case epic
    /// Only for Tasks of a Project that uses sprints.
    case sprint
    case plannedDate
    case deadline

    public var id: Self { self }

    /// The same property in views and filters, which also has its name.
    public var taskProperty: TaskProperty {
        switch self {
        case .status: .status
        case .priority: .priority
        case .estimate: .estimate
        case .labels: .label
        case .agent: .agent
        case .project: .project
        case .epic: .epic
        case .sprint: .sprint
        case .plannedDate: .plannedDate
        case .deadline: .deadline
        }
    }

    public var name: String { self == .labels ? "Labels" : taskProperty.definition.name }

    /// The action that opens its menu, with its title and shortcut.
    public var action: AppAction {
        switch self {
        case .status: .changeStatus
        case .priority: .setPriority
        case .estimate: .setEstimate
        case .labels: .setLabels
        case .agent: .setAgent
        case .project: .moveToProject
        case .epic: .setEpic
        case .sprint: .setSprint
        case .plannedDate: .setPlannedDate
        case .deadline: .setDeadline
        }
    }

    public func isSet(in values: TaskPropertyValues) -> Bool {
        switch self {
        case .status: true
        case .priority: values.priority != nil
        case .estimate: values.estimate != nil
        case .labels: !values.labels.isEmpty
        case .agent: values.agent != nil
        case .project: values.project != nil
        case .epic: values.epic != nil
        case .sprint: values.sprint != nil
        case .plannedDate: values.plannedDate != nil
        case .deadline: values.deadline != nil
        }
    }
}

/// The values of a Task's properties, of a stored Task or of one that is still being written.
public struct TaskPropertyValues: Hashable, Sendable {
    public var status: Status
    public var priority: Priority?
    /// As the Project names it; nil also when the Project does not use estimates.
    public var estimate: EstimateValue?
    public var labels: [TaskLabel]
    public var agent: String?
    public var project: Project?
    public var epic: EpicSummary?
    /// Comes with the epic, which shows it.
    public var milestone: MilestoneSummary?
    /// The one the Task is in now; nil also when the Project does not use sprints.
    public var sprint: Sprint?
    public var plannedDate: Day?
    public var deadline: Day?

    public init(
        status: Status, priority: Priority? = nil, estimate: EstimateValue? = nil, labels: [TaskLabel] = [],
        agent: String? = nil, project: Project? = nil, epic: EpicSummary? = nil, milestone: MilestoneSummary? = nil,
        sprint: Sprint? = nil, plannedDate: Day? = nil, deadline: Day? = nil
    ) {
        self.status = status
        self.priority = priority
        self.estimate = estimate
        self.labels = labels
        self.agent = agent
        self.project = project
        self.epic = epic
        self.milestone = milestone
        self.sprint = sprint
        self.plannedDate = plannedDate
        self.deadline = deadline
    }

    public init(_ details: TaskDetails, project: Project?) {
        let task = details.task
        self.init(
            status: details.status, priority: task.priority, estimate: details.estimate, labels: details.labels,
            agent: task.agent, project: project, epic: details.epic.map(EpicSummary.init),
            milestone: details.milestone.map(MilestoneSummary.init), sprint: details.sprint,
            plannedDate: task.plannedDate, deadline: task.deadline)
    }
}
