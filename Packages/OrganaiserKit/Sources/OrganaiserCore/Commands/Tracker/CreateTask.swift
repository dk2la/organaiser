import Foundation

/// Creates a Task. It lands in Backlog (or the given Status) and gets the next Task key: from its Project's counter
/// (`ORG-3`) when it is created in a Project, else from the shared `T` counter.
public struct CreateTask: Command, Hashable {
    public static let name = "create_task"
    public static let summary = """
        Create a Task. It lands in the first Backlog Status of its Project unless a Status is given, and gets the next \
        Task key: from its Project's counter (e.g. ORG-3) when created in a Project, else from the shared T counter \
        (e.g. T-12).
        """
    public static let argumentDescriptions = [
        "title": "The Task's title.",
        "projectKey": "The Project key of the Project to put the Task in (any case); omit to leave it untriaged.",
        "deadline": "The day by which the Task must be done, as YYYY-MM-DD; omit for no Deadline.",
        "plannedDate": "The day the user intends to work on the Task, as YYYY-MM-DD; omit for no Planned date.",
        "priority": "How much the Task matters; omit for no priority.",
        "labels": """
            Labels for the Task, by name (any case) or id: those of its Project and the shared ones, as list_labels \
            returns them; omit for none.
            """,
        "note": "The id of the Note the Task comes from (as list_notes returns it); omit when it comes from no Note.",
        "statusID": """
            The id of the Status to put the Task in, one of its Project's own (from list_statuses with its projectKey) \
            or, without a Project, one of those for Tasks without a Project; omit for Backlog.
            """,
        "parent": """
            The Task key or id of the Task to make this one a subtask of; it takes the Project, the priority and, in \
            the same Project, the epic of its parent unless they are given. Omit when it is no subtask.
            """,
        "clear": "The fields the Task is to be without, e.g. priority: a subtask then does not take it from its parent."
    ]

    public var title: String
    /// The Project key of the Project to put the Task in (any case); nil leaves it untriaged.
    public var projectKey: String?
    /// The Task's Deadline; nil for none.
    public var deadline: Day?
    /// The Task's Planned date; nil for none.
    public var plannedDate: Day?
    public var priority: Priority?
    /// Names or ids of the Task's labels; nil for none.
    public var labels: [String]?
    /// The Note the Task comes from (it then lists the Task); nil for none.
    public var note: Note.ID?
    /// The Status to put the Task in; nil for Backlog.
    public var statusID: Status.ID?
    /// The Task key or id of the Task it is a subtask of; nil for none.
    public var parent: String?
    /// The fields the Task is to be without, although it would take them from its parent; nil for none.
    public var clear: [ClearableTaskField]?

    public init(
        title: String, projectKey: String? = nil, deadline: Day? = nil, plannedDate: Day? = nil,
        priority: Priority? = nil, labels: [String]? = nil, note: Note.ID? = nil, statusID: Status.ID? = nil,
        parent: String? = nil, clear: [ClearableTaskField]? = nil
    ) {
        self.title = title
        self.projectKey = projectKey
        self.deadline = deadline
        self.plannedDate = plannedDate
        self.priority = priority
        self.labels = labels
        self.note = note
        self.statusID = statusID
        self.parent = parent
        self.clear = clear
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Task {
        try context.createTask(
            title: title, status: statusID.map(StatusChoice.id), note: note,
            properties: TaskFields(
                projectKey: projectKey, priority: priority, deadline: deadline, plannedDate: plannedDate,
                labels: labels, parent: parent),
            clearing: Set(clear ?? []))
    }
}

extension TrackerState {
    /// Hands out the next Task key for `prefix`. Numbers are never reused.
    mutating func nextTaskKey(prefix: String) -> TaskKey {
        var counter = taskKeyCounters[prefix] ?? TaskKeyCounter(prefix: prefix, lastNumber: 0)
        counter.lastNumber += 1
        taskKeyCounters[prefix] = counter
        return TaskKey(prefix: prefix, number: counter.lastNumber)
    }
}
