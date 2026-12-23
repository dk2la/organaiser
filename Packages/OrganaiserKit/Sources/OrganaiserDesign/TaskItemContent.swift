import OrganaiserCore

/// What a row or card of the Tracker shows: the Task key, the title, and only the properties that are set,
/// without captions. Plain data, the same for list and board, Mac and iPhone.
public struct TaskItemContent: Hashable, Sendable {
    public var key: String
    public var title: String
    /// Whether the user wants to see the Task key.
    public var showsKey = true
    /// nil when the Task has no priority.
    public var priority: PriorityGlyph?
    /// nil when the user does not want to see it.
    public var status: StatusMark?
    /// Whether a card shows it too: not when the column says it already.
    public var showsStatusOnCard = false
    /// Whether a card shows its priority: not when the column or the swimlane says it already.
    public var showsPriorityOnCard = true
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

    /// A Task found by searching, with its earlier keys, one of which may have been typed.
    public init(_ found: TaskSearchResult, on days: RelativeDays) {
        // The Status is the only one of its set known here, so a Started one shows half full.
        self.init(task: found.task, status: found.status, in: [found.status], on: days)
        add(.earlierKeys(found.task.aliases ?? []))
    }

    init(key: String, title: String, priority: PriorityGlyph?, status: StatusMark?) {
        self.key = key
        self.title = title
        self.priority = priority
        self.status = status
    }

    /// Adds a value at the place of its kind, after others of the same kind; nil adds nothing.
    public mutating func add(_ value: TaskValue?) {
        guard let value else { return }
        values.insert(value, at: values.firstIndex { $0.kind > value.kind } ?? values.endIndex)
    }

    /// The whole Task as the one sentence VoiceOver reads.
    public var sentence: String {
        let parts = [title, showsKey ? key : nil, status?.name, priority?.name.lowercased()].compactMap(\.self)
        return (parts + values.map(\.spoken)).joined(separator: ", ")
    }
}
