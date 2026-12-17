/// Changes a Task's title and/or description. Arguments left out stay as they are.
public struct EditTask: Command {
    public static let name = "edit_task"
    public static let summary = """
        Change the title and/or the description of a Task. Leave an argument out to keep it; \
        pass an empty description to remove it.
        """
    public static let argumentDescriptions = [
        "task": "The Task key (e.g. T-3) or the Task id.",
        "title": "The new title; must not be empty.",
        "description": "The new description; an empty string removes it."
    ]

    public var task: String
    public var title: String?
    public var description: String?

    public init(task: String, title: String? = nil, description: String? = nil) {
        self.task = task
        self.title = title
        self.description = description
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Task {
        var edited = try context.state.task(referencedBy: task)
        if let title {
            let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else {
                throw .validation(field: "title", message: "A Task needs a title.")
            }
            edited.title = title
        }
        if let description {
            let description = description.trimmingCharacters(in: .whitespacesAndNewlines)
            edited.description = description.isEmpty ? nil : description
        }
        context.state.tasks[edited.id] = edited
        return edited
    }
}
