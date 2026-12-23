import OrganaiserCore

/// What a row or card of the Tracker shows: the Task key, the title, and only the properties that are set,
/// without captions. Plain data, the same for list and board, Mac and iPhone.
public struct TaskItemContent: Hashable, Sendable {
    public var key: String
    public var title: String
    /// nil when the Task has no priority.
    public var priority: PriorityGlyph?
    /// A row shows the Status as an icon; a card leaves it to the column and only reads it out.
    public var status: StatusMark?
    /// The small values that are set, in the order of `TaskValue.Kind`.
    public private(set) var values: [TaskValue] = []

    /// - Parameter statuses: the Statuses of the Task's set, for the icon of a Started one.
    public init(task: Task, status: Status?, in statuses: some Sequence<Status>, on days: RelativeDays) {
        let isClosed = status?.category.isClosed ?? false
        key = task.key.description
        title = task.title
        priority = task.priority.map { PriorityGlyph($0) }
        self.status = status.map { StatusMark($0, in: statuses) }
        add(.planned(task.plannedDate, isClosed: isClosed, on: days))
        add(.deadline(task.deadline, isClosed: isClosed, on: days))
    }

    /// Adds a value at the place of its kind, after others of the same kind; nil adds nothing.
    public mutating func add(_ value: TaskValue?) {
        guard let value else { return }
        values.insert(value, at: values.firstIndex { $0.kind > value.kind } ?? values.endIndex)
    }

    /// The whole Task as the one sentence VoiceOver reads.
    public var sentence: String {
        let parts = [title, key, status?.name, priority?.name.lowercased()].compactMap(\.self)
        return (parts + values.map(\.spoken)).joined(separator: ", ")
    }
}
