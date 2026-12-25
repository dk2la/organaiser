/// Which Tasks a view shows: conditions, and groups of conditions inside them.
public struct TaskFilter: Hashable, Codable, Sendable {
    public enum Match: String, Hashable, Codable, Sendable, CaseIterable {
        case all
        case any
    }

    /// Whether a Task has to pass all conditions and groups or any one of them; nil is all.
    public var match: Choice<Match>?
    public var conditions: [TaskCondition]?
    /// Filters within this one. An empty one changes nothing.
    public var groups: [TaskFilter]?

    public init(match: Match? = nil, conditions: [TaskCondition] = [], groups: [TaskFilter] = []) {
        self.match = match.map { Choice($0) }
        self.conditions = conditions.isEmpty ? nil : conditions
        self.groups = groups.isEmpty ? nil : groups
    }

    /// The Tasks that pass every one of `filters`, in as few groups as possible, so it still reads well.
    public static func every(of filters: [TaskFilter]) -> TaskFilter {
        var result = TaskFilter()
        for filter in filters {
            let conditions = filter.conditions ?? [], groups = filter.groups ?? []
            // How the parts are matched does not matter when there is only one.
            let isFlat = filter.match.map { $0.known == .all } ?? true || conditions.count + groups.count < 2
            result.conditions = (result.conditions ?? []) + (isFlat ? conditions : [])
            result.groups = (result.groups ?? []) + (isFlat ? groups : [filter])
        }
        return TaskFilter(conditions: result.conditions ?? [], groups: result.groups ?? [])
    }

    /// The Tasks of one epic, by its id or name.
    public static func epic(_ epic: String) -> TaskFilter {
        TaskFilter(conditions: [TaskCondition(.epic, .isOneOf, [epic])])
    }

    /// The Tasks of one sprint, by its id or name.
    public static func sprint(_ sprint: String) -> TaskFilter {
        TaskFilter(conditions: [TaskCondition(.sprint, .isOneOf, [sprint])])
    }

    /// The Tasks of one Project, by its id or Project key; for nil the Tasks without a Project.
    public static func project(_ project: String?) -> TaskFilter {
        TaskFilter(conditions: [
            project.map { TaskCondition(.project, .isOneOf, [$0]) } ?? TaskCondition(.project, .hasNone)
        ])
    }
}

extension TaskFilter: ArgumentsDescribing {
    public static let argumentDescriptions = [
        "match": "all (default): a Task has to pass every condition and group; any: one is enough.",
        "conditions": "The conditions on single properties.",
        "groups": "Filters inside this one, e.g. to combine all and any. Each has conditions and groups of its own."
    ]
}

/// One condition: a property, an operator and the values to compare with.
public struct TaskCondition: Hashable, Codable, Sendable {
    public var property: Choice<TaskProperty>
    public var `operator`: Choice<FilterOperator>
    /// See `argumentDescriptions`. A stored condition holds the ids of records, because names and keys can change.
    public var values: [String]?

    public init(_ property: TaskProperty, _ operator: FilterOperator, _ values: [String]? = nil) {
        self.property = Choice(property)
        self.operator = Choice(`operator`)
        self.values = values
    }
}

extension TaskCondition: ArgumentsDescribing {
    public static let argumentDescriptions = [
        "property": "The property of the Task to look at. text is its title, description and Task keys.",
        "operator": """
            project, status, statusCategory, priority, epic, milestone, sprint, estimate, parent, agent and today \
            take is (one of the values), isNot (none of them) and, except the two Statuses, hasNone (not set) and \
            hasAny (set). deadline, plannedDate, created and completed take is, isNot, before and after (with one \
            value) and, except created, hasNone and hasAny. text takes includesAny, includesAll and includesNone; \
            label, relation and link (a Task can have several) take these, hasNone and hasAny.
            """,
        "values": """
            What to compare with; omit for hasNone and hasAny. project: Project keys or ids. status: Status names \
            or ids (a name means that Status in every Project). \
            statusCategory and priority: their names, e.g. started or urgent. \
            label: label names or ids (a name means that label in every Project). \
            epic and milestone: their names or ids (a name means every one that has it). \
            sprint: current, next or previous, which move with the time (in every Project that uses sprints), or \
            names, numbers or ids. \
            estimate: points or T-shirt sizes, e.g. 3 or M (which is 3). \
            parent (the Task it is a subtask of): Task keys or ids. \
            agent: the names of Agents, in any case. \
            relation: blocked (by an open Task), blocking (an open Task), related, duplicate or duplicated (others are \
            duplicates of it); hasAny is one of these and hasNone is none of them, so a Relation with a blocker that \
            is closed does not count. \
            link: the states of its pull requests: draft, open, reviewRequested, readyForMerge (these two are open \
            too), merged or closed. \
            today (why an open Task needs attention today; the first that fits): overdue, dueToday, planned (for today \
            or earlier) or started. \
            Days: YYYY-MM-DD, or today, yesterday, tomorrow, thisWeek, lastWeek, nextWeek, thisMonth, lastMonth or \
            nextMonth, which move with the day (overdue is before today). text: words or phrases, ignoring case.
            """
    ]
}

/// How a condition compares a property with its values.
public enum FilterOperator: String, Hashable, Codable, Sendable, CaseIterable {
    /// The property is one of the values.
    case isOneOf = "is"
    /// The property is none of the values, or not set.
    case isNot
    case includesAny
    case includesAll
    case includesNone
    case before
    case after
    /// The property is not set.
    case hasNone
    /// The property is set, to whatever value.
    case hasAny

    /// How many values a condition with the operator has.
    enum ValueCount {
        case zero, one, any
    }

    var valueCount: ValueCount {
        switch self {
        case .hasNone, .hasAny: .zero
        case .before, .after: .one
        case .isOneOf, .isNot, .includesAny, .includesAll, .includesNone: .any
        }
    }
}

/// A day or a range of days that moves with today.
enum RelativeDay: String, CaseIterable {
    case today
    case yesterday
    case tomorrow
    case thisWeek
    case lastWeek
    case nextWeek
    case thisMonth
    case lastMonth
    case nextMonth

    /// The name shown to the user, e.g. "This week".
    var name: String {
        switch self {
        case .today: "Today"
        case .yesterday: "Yesterday"
        case .tomorrow: "Tomorrow"
        case .thisWeek: "This week"
        case .lastWeek: "Last week"
        case .nextWeek: "Next week"
        case .thisMonth: "This month"
        case .lastMonth: "Last month"
        case .nextMonth: "Next month"
        }
    }

    /// The days it stands for on `today`, when weeks start on `firstWeekday` (1 = Sunday).
    func days(today: Day, firstWeekday: Int) -> ClosedRange<Day> {
        switch self {
        case .today: today...today
        case .yesterday: today.adding(days: -1)...today.adding(days: -1)
        case .tomorrow: today.adding(days: 1)...today.adding(days: 1)
        case .thisWeek: Self.week(of: today, firstWeekday: firstWeekday)
        case .lastWeek: Self.week(of: today.adding(days: -7), firstWeekday: firstWeekday)
        case .nextWeek: Self.week(of: today.adding(days: 7), firstWeekday: firstWeekday)
        case .thisMonth: Self.month(of: today)
        case .lastMonth: Self.month(of: Day(year: today.year, month: today.month, day: 1).adding(days: -1))
        case .nextMonth: Self.month(of: Self.month(of: today).upperBound.adding(days: 1))
        }
    }

    private static func week(of day: Day, firstWeekday: Int) -> ClosedRange<Day> {
        // Monday is 2 in `firstWeekday`.
        let start = day.adding(days: -((day.daysAfterMonday + 2 - firstWeekday + 7) % 7))
        return start...start.adding(days: 6)
    }

    private static func month(of day: Day) -> ClosedRange<Day> {
        let start = Day(year: day.year, month: day.month, day: 1)
        let next = day.month == 12
            ? Day(year: day.year + 1, month: 1, day: 1) : Day(year: day.year, month: day.month + 1, day: 1)
        return start...next.adding(days: -1)
    }
}
