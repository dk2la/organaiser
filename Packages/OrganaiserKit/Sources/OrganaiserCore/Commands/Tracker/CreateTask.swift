import Foundation

/// Creates a Task. It lands in Backlog and gets the next Task key: from its Project's counter
/// (`ORG-3`) when it is created in a Project, else from the shared `T` counter.
public struct CreateTask: Command, Hashable {
    public static let name = "create_task"
    public static let summary = """
        Create a Task. It lands in Backlog and gets the next Task key: from its Project's counter (e.g. ORG-3) \
        when created in a Project, else from the shared T counter (e.g. T-12).
        """
    public static let argumentDescriptions = [
        "title": "The Task's title.",
        "projectKey": "The Project key of the Project to put the Task in (any case); omit to leave it untriaged."
    ]

    public var title: String
    /// The Project key of the Project to put the Task in (any case); nil leaves it untriaged.
    public var projectKey: String?

    public init(title: String, projectKey: String? = nil) {
        self.title = title
        self.projectKey = projectKey
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Task {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            throw .validation(field: "title", message: "A Task needs a title.")
        }
        guard let backlog = context.state.backlog else { throw .notFound("The Backlog Status") }
        let project = try projectKey.map { key throws(CommandError) in try context.state.requireProject(withKey: key) }

        let task = Task(
            id: context.newID(),
            key: context.state.nextTaskKey(prefix: project?.key ?? TaskKey.noProjectPrefix),
            title: title,
            statusID: backlog.id,
            createdAt: context.now,
            projectID: project?.id
        )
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
