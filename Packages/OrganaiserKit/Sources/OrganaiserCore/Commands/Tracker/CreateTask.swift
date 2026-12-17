import Foundation

/// Creates a Task. It lands in Backlog and gets the next Task key.
public struct CreateTask: Command {
    public static let name = "create_task"
    public static let summary = "Create a Task. It lands in Backlog and gets the next Task key (e.g. T-12)."
    public static let argumentDescriptions = ["title": "The Task's title."]

    public var title: String

    public init(title: String) {
        self.title = title
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Task {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            throw .validation(field: "title", message: "A Task needs a title.")
        }
        guard let backlog = context.state.backlog else { throw .notFound("The Backlog Status") }

        let task = Task(
            id: context.newID(),
            key: context.state.nextTaskKey(prefix: TaskKey.noProjectPrefix),
            title: title,
            statusID: backlog.id,
            createdAt: context.now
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
