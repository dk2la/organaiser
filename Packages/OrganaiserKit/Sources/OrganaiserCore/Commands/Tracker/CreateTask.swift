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
        "note": "The id of the Note the Task comes from (as list_notes returns it); omit when it comes from no Note.",
        "statusID": """
            The id of the Status to put the Task in, one of its Project's own (from list_statuses with its projectKey) \
            or, without a Project, one of those for Tasks without a Project; omit for Backlog.
            """
    ]

    public var title: String
    /// The Project key of the Project to put the Task in (any case); nil leaves it untriaged.
    public var projectKey: String?
    /// The Task's Deadline; nil for none.
    public var deadline: Day?
    /// The Task's Planned date; nil for none.
    public var plannedDate: Day?
    /// The Note the Task comes from (it then lists the Task); nil for none.
    public var note: Note.ID?
    /// The Status to put the Task in; nil for Backlog.
    public var statusID: Status.ID?

    public init(
        title: String, projectKey: String? = nil, deadline: Day? = nil, plannedDate: Day? = nil,
        note: Note.ID? = nil, statusID: Status.ID? = nil
    ) {
        self.title = title
        self.projectKey = projectKey
        self.deadline = deadline
        self.plannedDate = plannedDate
        self.note = note
        self.statusID = statusID
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Task {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            throw .validation(field: "title", message: "A Task needs a title.")
        }
        for (field, day) in [("deadline", deadline), ("plannedDate", plannedDate)] {
            if let day, !day.isValid { throw .validation(field: field, message: "\(day) is not a valid day.") }
        }
        let project = try projectKey.map { key throws(CommandError) in try context.state.requireProject(withKey: key) }
        let status = if let statusID {
            try context.state.status(withID: statusID, forTaskIn: project?.id)
        } else {
            try context.state.backlog(of: project?.id)
        }
        let source = try note.map { id throws(CommandError) in try context.state.requireNote(id) }

        var task = Task(
            id: context.newID(),
            key: context.state.nextTaskKey(prefix: project?.key ?? TaskKey.noProjectPrefix),
            title: title,
            statusID: status.id,
            createdAt: context.now,
            projectID: project?.id,
            deadline: deadline,
            plannedDate: plannedDate,
            noteID: source?.id
        )
        task.enter(status, at: context.now)
        context.state.tasks[task.id] = task
        return task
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
