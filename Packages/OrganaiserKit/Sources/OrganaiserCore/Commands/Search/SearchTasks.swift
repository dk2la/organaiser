import Foundation

/// Finds any Task, including Tasks completed long ago that the board's Done column no longer shows,
/// by text in its title or description or by any of its Task keys. Tasks in Trash are not found.
public struct SearchTasks: Query {
    public static let name = "search_tasks"
    public static let summary = """
        Search all Tasks (not those in Trash), including ones completed long ago that the board no longer \
        shows. Every word of the text must occur in the Task's title or description (ignoring case and \
        accents) or be one of its Task keys, current or earlier (e.g. T-3, any case). Tasks with a matching \
        key come first, then the newest Tasks. Each result has the Task, its Status and its Project (if any).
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
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else {
            throw .validation(field: "text", message: "Enter some text or a Task key to search for.")
        }
        let state = context.state
        return state.tasks.values
            .filter { !$0.isInTrash && $0.matches(every: words) }
            .sorted { lhs, rhs in
                let lhsKey = lhs.hasKey(in: words), rhsKey = rhs.hasKey(in: words)
                if lhsKey != rhsKey { return lhsKey }
                return (lhs.createdAt, lhs.id.uuidString) > (rhs.createdAt, rhs.id.uuidString)
            }
            .compactMap { task in
                guard let status = state.statuses[task.statusID] else { return nil }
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
