import Foundation

/// Finds any Task, including Tasks closed long ago that views no longer show,
/// by text in its title or description or by any of its Task keys. Tasks in Trash are not found.
public struct SearchTasks: Query {
    public static let name = "search_tasks"
    public static let summary = """
        Search all Tasks (not those in Trash), including ones completed long ago that list_tasks \
        leaves out. Every word of the text must occur in the Task's title or description (ignoring case and \
        accents) or be one of its Task keys, current or earlier (e.g. T-3, any case). Tasks with a matching \
        key come first, then the Tasks changed last. Each result has the Task, its Status and its Project (if any).
        """
    public static let argumentDescriptions = [
        "text": "Words to find in the title or description, or a Task key such as ORG-12 (current or earlier)."
    ]

    /// Words to find in the title or description, or a Task key (current or earlier).
    public var text: String

    public init(text: String) {
        self.text = text
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> [TaskSearchResult] {
        let words = text.foldedWords
        guard !words.isEmpty else {
            throw .validation(field: "text", message: "Enter some text or a Task key to search for.")
        }
        let state = context.state
        let recency = LastChangedFirst(state)
        let texts = context.searchTexts
        // Every Task key has a dash.
        let keys = words.map(\.text).filter { $0.contains("-") }
        return state.tasks.values
            .compactMap { task -> (task: Task, hasKey: Bool)? in
                guard !task.isInTrash else { return nil }
                let hasKey = keys.contains { task.hasKey(in: [$0]) }
                let texts = texts.texts(of: task)
                guard words.allSatisfy({ texts.contains(every: [$0]) || hasKey && task.hasKey(in: [$0.text]) })
                else { return nil }
                return (task, hasKey)
            }
            .sorted { $0.hasKey != $1.hasKey ? $0.hasKey : recency.isBefore($0.task, $1.task) }
            .compactMap { task, _ in
                guard let status = state.status(of: task) else { return nil }
                let project = task.projectID.flatMap { state.projects[$0] }
                return TaskSearchResult(task: task, status: status, project: project)
            }
    }
}

/// One Task found by `SearchTasks`, with the Status and Project a result row shows.
public struct TaskSearchResult: Hashable, Codable, Sendable, Identifiable {
    public var task: Task
    public var status: Status
    /// The Task's Project; nil for a Task without a Project.
    public var project: Project?

    public var id: Task.ID { task.id }

    public init(task: Task, status: Status, project: Project?) {
        self.task = task
        self.status = status
        self.project = project
    }
}

extension Task {
    /// Whether each of `words` is one of the Task's keys (current or earlier, any case) or occurs in its
    /// title or description, ignoring case and accents.
    func matches(every words: [String]) -> Bool {
        let searchable = title + "\n" + (description ?? "")
        return words.allSatisfy { word in
            hasKey(in: [word]) || searchable.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    /// Whether one of `words` is one of the Task's keys (current or earlier, any case).
    func hasKey(in words: [String]) -> Bool {
        allKeys.contains { key in words.contains { $0.caseInsensitiveCompare(key.description) == .orderedSame } }
    }
}
