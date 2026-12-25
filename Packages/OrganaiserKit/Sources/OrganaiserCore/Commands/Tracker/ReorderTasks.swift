import Foundation

/// Moves Tasks to another place in the Manual order, the one order all views share. It can change their fields too,
/// for a Task dropped into another group: a column of the board, a priority, a Project. All of it is one change.
public struct ReorderTasks: Command, Hashable {
    /// An end of the Manual order, and so of every group.
    public enum End: String, Hashable, Codable, Sendable, CaseIterable, ArgumentSchemaProviding {
        case top
        case bottom
    }

    public static let name = "reorder_tasks"
    public static let summary = """
        Move one or several Tasks to another place in the user's own order, the Manual order: one order for the whole \
        Tracker, which every view uses unless it asks for another ordering. Say where with after, with before, or \
        with end. Several Tasks keep their order among themselves. With set and clear it changes fields of the Tasks \
        in the same step, e.g. to put them at a place in another board column. The whole call is one Activity log \
        entry, undone together. Returns the Tasks in their new order.
        """
    public static let argumentDescriptions = [
        "tasks": "The Tasks to move, each once: Task keys (e.g. T-3) or Task ids.",
        "after": "The Task (key or id) to put them right after.",
        "before": """
            The Task (key or id) to put them right before. With after too, they go right after that one, and it has \
            to come before this one.
            """,
        "end": "Instead of after and before: top or bottom of the whole order.",
        "set": "New values for fields of all the Tasks; those left out stay as they are.",
        "clear": "The fields to remove from all the Tasks; projectKey takes them out of their Project."
    ]

    public var tasks: [String]
    public var after: String?
    public var before: String?
    public var end: End?
    public var set: TaskFields?
    public var clear: [ClearableTaskField]?

    /// Between the neighbours in the view where the Tasks are dropped. One of the two is enough.
    public init(
        _ tasks: [String], after: String? = nil, before: String? = nil,
        set: TaskFields? = nil, clear: [ClearableTaskField]? = nil
    ) {
        self.tasks = tasks
        self.after = after
        self.before = before
        self.set = set
        self.clear = clear
    }

    public init(
        _ tasks: [String], to end: End, set: TaskFields? = nil, clear: [ClearableTaskField]? = nil
    ) {
        self.tasks = tasks
        self.end = end
        self.set = set
        self.clear = clear
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> [Task] {
        guard !tasks.isEmpty else {
            throw .validation(field: "tasks", message: "Give at least one Task to move.")
        }
        var moved: Set<Task.ID> = []
        for (index, reference) in tasks.enumerated() {
            do throws(CommandError) {
                let task = try context.state.task(referencedBy: reference)
                guard moved.insert(task.id).inserted else {
                    throw .validation(field: "tasks", message: "Give each Task once.")
                }
            } catch {
                throw .item(path: "tasks[\(index)]", name: reference, error: error)
            }
        }
        let clearing = Set(clear ?? [])
        let wereOpen = moved.filter(context.state.isOpen)
        for (index, reference) in tasks.enumerated() {
            let task = try context.state.task(referencedBy: reference)
            do throws(CommandError) {
                _ = try context.changeTask(task.id, fields: set ?? TaskFields(), clearing: clearing, settled: moved)
            } catch {
                throw .item(path: "tasks[\(index)]", name: task.key.description, error: error)
            }
        }
        if set?.changesStatus ?? false { context.closeRelatives(of: wereOpen, keeping: moved) }
        let position = try position(of: moved, in: context.state)
        context.state.place(moved, at: position, now: context.now)
        return moved.compactMap { context.state.tasks[$0] }.sorted { ManualOrder(of: $0) < ManualOrder(of: $1) }
    }

    private func position(
        of moved: Set<Task.ID>, in state: TrackerState
    ) throws(CommandError) -> TrackerState.OrderPosition {
        let after = try after.map { reference throws(CommandError) in
            try Self.neighbour(reference, field: "after", of: moved, in: state)
        }
        let before = try before.map { reference throws(CommandError) in
            try Self.neighbour(reference, field: "before", of: moved, in: state)
        }
        switch (after, before, end) {
        case (nil, nil, .top?): return .top
        case (nil, nil, .bottom?): return .bottom
        case (let after?, nil, nil): return .after(after)
        case (nil, let before?, nil): return .before(before)
        case (let after?, let before?, nil):
            guard ManualOrder(of: after) < ManualOrder(of: before) else {
                throw .validation(field: "after", message: """
                    \(after.key) does not come before \(before.key) in the Manual order, so nothing goes between them.
                    """)
            }
            return .after(after)
        default:
            throw .validation(field: "end", message: """
                Say where to put the Tasks: after a Task, before one, or to the top or the bottom, but not both.
                """)
        }
    }

    private static func neighbour(
        _ reference: String, field: String, of moved: Set<Task.ID>, in state: TrackerState
    ) throws(CommandError) -> Task {
        let task = try state.task(referencedBy: reference)
        guard !moved.contains(task.id) else {
            throw .validation(field: field, message: "\(task.key) cannot be put next to itself.")
        }
        return task
    }
}
