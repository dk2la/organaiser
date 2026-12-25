/// What a view shows and how: which Tasks, in which groups and in which order. Every list, board and Saved view
/// is one, and `ListTasks` answers it.
///
/// It can be stored: whatever is not set has a default, and names (`Choice`) and fields (`UnknownFields`) added by
/// a later version are kept. A new option is a new optional field, added to the `Codable` part below too.
public struct ViewQuery: Hashable, Sendable {
    /// Only the Tasks that pass; nil shows every Task.
    public var filter: TaskFilter?
    /// The property the Tasks are grouped by; nil for one group.
    public var grouping: Choice<TaskGrouping>?
    /// The property each group is divided by again, e.g. the rows of a board.
    public var subgrouping: Choice<TaskGrouping>?
    /// The order within a group; nil is the Manual order.
    public var ordering: Choice<TaskOrdering>?
    /// How long completed and canceled Tasks show; nil is a week.
    public var closed: Choice<ClosedTasks>?
    /// Whether groups without Tasks are part of the result; nil leaves them out.
    public var showsEmptyGroups: Bool?
    private var unknownFields = UnknownFields()

    public init(
        filter: TaskFilter? = nil,
        grouping: TaskProperty? = nil,
        subgrouping: TaskProperty? = nil,
        ordering: TaskOrdering? = nil,
        closed: ClosedTasks? = nil,
        showsEmptyGroups: Bool? = nil
    ) {
        self.filter = filter
        self.grouping = grouping.map { Choice(rawValue: $0.rawValue) }
        self.subgrouping = subgrouping.map { Choice(rawValue: $0.rawValue) }
        self.ordering = ordering.map { Choice($0) }
        self.closed = closed.map { Choice($0) }
        self.showsEmptyGroups = showsEmptyGroups
    }

    /// A board: a column per Status, or per Status category for Tasks from more than one set, also when it is empty.
    public static func board(_ filter: TaskFilter? = nil) -> ViewQuery {
        ViewQuery(filter: filter, grouping: .status, showsEmptyGroups: true)
    }

    /// The Today list: the open Tasks that are overdue, due today, planned for today or earlier, or started, each in
    /// the first of these groups (`TodayGroup`) that fits, by priority and then in Manual order.
    /// `filter` narrows it further, e.g. to one Project.
    public static func today(_ filter: TaskFilter? = nil) -> ViewQuery {
        let isInToday = TaskCondition(.today, .isOneOf, TodayGroup.allCases.map(\.rawValue))
        return ViewQuery(
            filter: TaskFilter(conditions: [isInToday], groups: filter.map { [$0] } ?? []),
            grouping: .today, ordering: .priority)
    }
}

extension ViewQuery: ArgumentsDescribing {
    public static let argumentDescriptions = [
        "filter": "Only Tasks that pass these conditions; omit for every Task.",
        "grouping": """
            The property to group by; omit for one group. A group has the value of the property as in a condition \
            (no value for Tasks without one).
            """,
        "subgrouping": "A second property to divide each group by. The Tasks are then in the subgroups.",
        "ordering": """
            The order within a group: manual (default; the user's own order, which starts oldest first and changes \
            with reorder_tasks; closed Tasks last, the latest closed first), priority (urgent first), deadline or \
            plannedDate (earliest first), created or updated (latest first) or status (as on the board). \
            Tasks without a value come last.
            """,
        "closed": """
            How long completed and canceled Tasks show after closing: day, week (default), month, all or none. \
            hiddenClosedCount says how many are left out.
            """,
        "showsEmptyGroups": "true also returns groups without Tasks, where the property has a fixed list of values."
    ]
}

extension ViewQuery: Codable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case filter, grouping, subgrouping, ordering, closed, showsEmptyGroups
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        filter = try container.decodeIfPresent(TaskFilter.self, forKey: .filter)
        grouping = try container.decodeIfPresent(Choice<TaskGrouping>.self, forKey: .grouping)
        subgrouping = try container.decodeIfPresent(Choice<TaskGrouping>.self, forKey: .subgrouping)
        ordering = try container.decodeIfPresent(Choice<TaskOrdering>.self, forKey: .ordering)
        closed = try container.decodeIfPresent(Choice<ClosedTasks>.self, forKey: .closed)
        showsEmptyGroups = try container.decodeIfPresent(Bool.self, forKey: .showsEmptyGroups)
        unknownFields = try UnknownFields(in: decoder, besides: CodingKeys.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(filter, forKey: .filter)
        try container.encodeIfPresent(grouping, forKey: .grouping)
        try container.encodeIfPresent(subgrouping, forKey: .subgrouping)
        try container.encodeIfPresent(ordering, forKey: .ordering)
        try container.encodeIfPresent(closed, forKey: .closed)
        try container.encodeIfPresent(showsEmptyGroups, forKey: .showsEmptyGroups)
        try unknownFields.encode(to: encoder)
    }
}

/// A property that Tasks can be grouped by (`TaskPropertyDefinition.isGroupable`).
public struct TaskGrouping: RawRepresentable, CaseIterable, Hashable, Sendable {
    public let property: TaskProperty

    public init?(_ property: TaskProperty) {
        guard property.definition.isGroupable else { return nil }
        self.property = property
    }

    public init?(rawValue: String) {
        guard let property = TaskProperty(rawValue: rawValue) else { return nil }
        self.init(property)
    }

    public var rawValue: String { property.rawValue }

    public static var allCases: [TaskGrouping] { TaskProperty.allCases.compactMap { TaskGrouping($0) } }
}

/// The order of the Tasks within a group. Tasks that are equal in it are in Manual order.
public enum TaskOrdering: String, Hashable, Codable, Sendable, CaseIterable {
    /// The Manual order (`ReorderTasks`): oldest first until the user changes it. Closed Tasks come last,
    /// the latest closed first.
    case manual
    /// Urgent first, no priority last.
    case priority
    /// The earliest first, no Deadline last.
    case deadline
    /// The earliest first, no Planned date last.
    case plannedDate
    /// The newest first.
    case created
    /// The latest changed first.
    case updated
    /// The order of the Statuses on the board.
    case status
}

/// How long completed and canceled Tasks show in a view after they were closed.
public enum ClosedTasks: String, Hashable, Codable, Sendable, CaseIterable {
    case day
    case week
    case month
    case all
    /// Not at all. (Not called `none`, which would read as nil, the default, in an optional.)
    case hidden = "none"

    /// How many days `week` is, the default.
    public static let daysInWeek = 7
}
