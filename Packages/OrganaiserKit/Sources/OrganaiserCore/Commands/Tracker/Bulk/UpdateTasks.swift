import Foundation

/// Changes several Tasks, each with its own values, as one change: one Activity log entry, undone together.
public struct UpdateTasks: Command, Hashable {
    public static let name = "update_tasks"
    public static let summary = """
        Change several Tasks in one step, each with its own values. Fields left out (or null) stay as they are; \
        list the fields to remove in clear. If one update is invalid nothing changes, and the error names it. The \
        whole call is one Activity log entry, undone together. Returns the changed Tasks in the order given. \
        Tasks that get another open Status go to the top of it in the Manual order.
        """
    public static let argumentDescriptions = [
        "updates": "The changes, one per Task; at least one, and each Task only once."
    ]

    public var updates: [TaskUpdate]

    public init(_ updates: [TaskUpdate]) {
        self.updates = updates
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> [Task] {
        guard !updates.isEmpty else {
            throw .validation(field: "updates", message: "Give at least one Task to change.")
        }
        var updated: [Task.ID] = []
        var inNewGroup: Set<Task.ID> = []
        var indexes: [Task.ID: Int] = [:]
        var wereOpen: Set<Task.ID> = [], withOwnStatus: Set<Task.ID> = []
        let withOwnProject = Set(updates.filter(\.changesProject).compactMap { update in
            try? context.state.task(referencedBy: update.task).id
        })
        for (index, update) in updates.enumerated() {
            var name = update.task
            do throws(CommandError) {
                let task = try context.state.task(referencedBy: update.task)
                name = task.key.description
                if let earlier = indexes.updateValue(index, forKey: task.id) {
                    throw .validation(
                        field: "task", message: "updates[\(earlier)] already changes this Task; give each Task once.")
                }
                if context.state.isOpen(task.id) { wereOpen.insert(task.id) }
                if update.fields.changesStatus { withOwnStatus.insert(task.id) }
                let changed = try context.changeTask(
                    task.id, title: update.title, fields: update.fields, clearing: Set(update.clear ?? []),
                    settled: withOwnProject)
                updated.append(task.id)
                if update.fields.changesStatus, changed.statusID != task.statusID { inNewGroup.insert(task.id) }
            } catch {
                throw .item(path: "updates[\(index)]", name: name, error: error)
            }
        }
        context.closeRelatives(of: wereOpen, keeping: withOwnStatus)
        context.state.placeAtTopOfGroup(inNewGroup, now: context.now)
        return updated.compactMap { context.state.tasks[$0] }
    }
}

/// The changes to one Task in `UpdateTasks`. In JSON its fields stand next to the Task.
public struct TaskUpdate: Hashable, Codable, Sendable, ArgumentsDescribing {
    public static let argumentDescriptions = TaskFields.argumentDescriptions.merging([
        "task": "The Task key (e.g. T-3) or the Task id.",
        "title": "The new title; must not be empty.",
        "clear": "The fields to remove from the Task; projectKey takes it out of its Project."
    ]) { $1 }

    /// The Task key (e.g. "T-3") or the Task id.
    public var task: String
    public var title: String?
    /// The new values; those left nil stay as they are.
    public var fields: TaskFields
    /// The fields to remove.
    public var clear: [ClearableTaskField]?

    public init(
        task: String, title: String? = nil, fields: TaskFields = TaskFields(), clear: [ClearableTaskField]? = nil
    ) {
        self.task = task
        self.title = title
        self.fields = fields
        self.clear = clear
    }

    fileprivate var changesProject: Bool { fields.projectKey != nil || clear?.contains(.projectKey) ?? false }

    private enum CodingKeys: String, CodingKey {
        case task, title, clear
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        task = try container.decode(String.self, forKey: .task)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        clear = try container.decodeIfPresent([ClearableTaskField].self, forKey: .clear)
        fields = try TaskFields(from: decoder)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(task, forKey: .task)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encodeIfPresent(clear, forKey: .clear)
        try fields.encode(to: encoder)
    }
}
