/// The Tasks of a view in groups, as `ListTasks` returns them.
public struct ViewResult: Hashable, Codable, Sendable {
    /// The current day in the user's time zone, for Deadline marks.
    public var today: Day
    /// The groups in order. Without a grouping there is one, also when it is empty.
    public var groups: [TaskGroup]
    /// How many Tasks the view shows; a Task that is in several groups counts once.
    public var count: Int
    /// How many Tasks pass the filter but were closed too long ago to show.
    public var hiddenClosedCount: Int
    /// The Statuses of every set the view can show Tasks of, each set in board order, with Duplicate while a
    /// Task is in it.
    public var statuses: [Status]
    /// The labels Tasks of the view can have, by name. The `labelIDs` of the Tasks are ids of these.
    public var labels: [TaskLabel]
    /// The epics Tasks of the view can be in, and their milestones, both in the user's order.
    public var epics: [EpicSummary]
    public var milestones: [MilestoneSummary]
    /// The Tasks shown that an open Task blocks.
    public var blockedTaskIDs: Set<Task.ID>
    /// The Tasks that Tasks of the view are subtasks of, also those the view does not show; in no particular order.
    public var parents: [TaskSummary]
    /// How much of its subtasks is done, by the id of the Task. Tasks without subtasks that count are not in it.
    var progress: [String: TaskProgress]

    /// The Projects the filter asks for that are in Trash or no longer exist: the view cannot show their Tasks.
    public var missingProjects: [MissingProject] = []

    /// Whether to mark `task` as blocked.
    public func isBlocked(_ task: Task) -> Bool { blockedTaskIDs.contains(task.id) }

    /// The Task that `task` is a subtask of; nil for none.
    public func parent(of task: Task) -> TaskSummary? {
        task.parentID.flatMap { id in parents.first { $0.id == id } }
    }

    /// The Task that the Tasks of `group` are subtasks of; nil when they are not grouped by parent, or have none.
    public func parent(of group: TaskGroup) -> TaskSummary? {
        group.property == .parent ? parents.first { $0.id.uuidString == group.value } : nil
    }

    /// How much of the subtasks of `task` is done, whether the view shows them or not; nil when it has none that count.
    public func progress(of task: Task) -> TaskProgress? { progress[task.id.uuidString] }

    public func status(of task: Task) -> Status? {
        statuses.first { $0.id == task.statusID }
    }

    /// The labels of `task`, by name.
    public func labels(of task: Task) -> [TaskLabel] {
        guard let ids = task.labelIDs else { return [] }
        return labels.filter { ids.contains($0.id) }
    }

    /// The epic of `task`.
    public func epic(of task: Task) -> EpicSummary? {
        task.epicID.flatMap { id in epics.first { $0.id == id } }
    }

    /// The milestone of `task`.
    public func milestone(of task: Task) -> MilestoneSummary? {
        task.milestoneID.flatMap { id in milestones.first { $0.id == id } }
    }

    /// The Statuses `task` can move to: those of its own set without the reserved Duplicate.
    public func statuses(for task: Task) -> [Status] {
        let duplicate = Status.duplicateID(of: task.projectID)
        return statuses.filter { $0.projectID == task.projectID && $0.id != duplicate }
    }

    /// The Status `group` stands for; nil when the Tasks are not grouped by Status.
    public func status(of group: TaskGroup) -> Status? {
        group.property == .status ? statuses.first { $0.id.uuidString == group.value } : nil
    }

    /// The Status category `group` stands for, also when it stands for one Status of it.
    public func category(of group: TaskGroup) -> StatusCategory? {
        group.property == .statusCategory
            ? group.value.flatMap(StatusCategory.init(rawValue:)) : status(of: group)?.category
    }

    /// The group new Tasks land in on a board: the first Backlog one.
    public var newTaskGroupID: TaskGroup.ID? {
        groups.first { category(of: $0) == .backlog }?.id
    }

    /// Whether `task` is overdue or its Deadline is soon (see `DeadlineMark`); closed Tasks
    /// are never marked.
    public func deadlineMark(for task: Task) -> DeadlineMark? {
        let isClosed = status(of: task)?.category.isClosed ?? false
        return DeadlineMark.mark(deadline: task.deadline, today: today, isClosed: isClosed)
    }
}

/// The Tasks of a view that have the same value for a property.
public struct TaskGroup: Hashable, Codable, Sendable, Identifiable {
    /// The property the group stands for a value of; nil when the Tasks are not grouped. Tasks from more than one
    /// set of Statuses are grouped by `statusCategory` when the query asks for `status`.
    public var property: TaskProperty?
    /// The value, written as in a condition: the id of a record, a name such as `urgent`, or a day.
    /// nil for the Tasks without one.
    public var value: String?
    /// The name of the value, e.g. of the Status.
    public var name: String
    /// How many Tasks the group shows, in its subgroups too.
    public var count: Int
    /// How many Tasks of the group were closed too long ago to show.
    public var hiddenClosedCount: Int
    /// The Tasks in order; empty when they are in `subgroups`.
    public var tasks: [Task]
    /// The groups of the second level; nil when there is none.
    public var subgroups: [TaskGroup]?

    /// Unique among the groups next to it.
    public var id: String { "\(property?.rawValue ?? ""):\(value ?? "")" }

    /// The Tasks of the group and its subgroups.
    public var allTasks: [Task] { subgroups?.flatMap(\.tasks) ?? tasks }
}
