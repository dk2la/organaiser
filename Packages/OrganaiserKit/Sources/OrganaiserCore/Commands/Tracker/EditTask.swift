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
        try context.updateTask(task, title: title, fields: TaskFields(description: description))
    }
}
