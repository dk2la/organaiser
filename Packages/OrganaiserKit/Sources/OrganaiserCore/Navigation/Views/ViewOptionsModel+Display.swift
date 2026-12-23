/// One choice in a menu of display options.
public struct DisplayOption<Value>: Hashable, Sendable, Identifiable
where Value: RawRepresentable & CaseIterable & Sendable, Value.RawValue == String {
    /// nil for "None".
    public let value: Choice<Value>?
    public let name: String
    public let isSelected: Bool

    public var id: String { value?.rawValue ?? "" }
}

/// Display options: how the view arranges its Tasks and what rows and cards show. The filter is not touched.
///
/// Every menu lists the current choice, also one that only a later version knows, by its stored name. Choosing
/// a default clears the setting, so a view set back to its defaults equals an untouched one.
extension ViewOptionsModel {
    // MARK: Layout

    public var layout: ViewLayout { settings.effectiveLayout }

    public func setLayout(_ layout: ViewLayout) {
        settings.layout = layout == .list ? nil : Choice(layout)
    }

    // MARK: Grouping

    /// The properties to group by: the sections of a list, the columns of a board. A board always has columns.
    public var groupings: [DisplayOption<TaskGrouping>] {
        let current = settings.effectiveGrouping
        let none: [DisplayOption<TaskGrouping>] = layout == .board ? [] : [Self.none(isSelected: current == nil)]
        return none + Self.options(offeredGroupings, current: current, name: \.name)
    }

    /// Choosing "None" also ends the second grouping, as does a property that says the same as the second one.
    public func select(grouping: DisplayOption<TaskGrouping>) {
        settings.query.grouping = grouping.value
        guard let first = grouping.value else {
            settings.query.subgrouping = nil
            return
        }
        if let first = first.known, let second = settings.query.subgrouping?.known, !first.canBeDivided(by: second) {
            settings.query.subgrouping = nil
        }
    }

    /// The properties to divide the groups by: the rows (swimlanes) of a board. Empty without a first grouping.
    public var subgroupings: [DisplayOption<TaskGrouping>] {
        guard let first = settings.effectiveGrouping else { return [] }
        let current = settings.query.subgrouping
        let fitting = offeredGroupings.filter { first.known?.canBeDivided(by: $0) ?? true }
        return [Self.none(isSelected: current == nil)] + Self.options(fitting, current: current, name: \.name)
    }

    public func select(subgrouping: DisplayOption<TaskGrouping>) {
        guard settings.effectiveGrouping != nil else { return }
        // The columns a board has by default are stored with their rows: a second grouping needs a first one.
        if subgrouping.value != nil { settings.query.grouping = settings.effectiveGrouping }
        settings.query.subgrouping = subgrouping.value
    }

    public var showsEmptyGroups: Bool { settings.effectiveShowsEmptyGroups }

    public func setShowsEmptyGroups(_ shows: Bool) {
        settings.query.showsEmptyGroups = shows == settings.showsEmptyGroupsByDefault ? nil : shows
    }

    // MARK: Order and closed Tasks

    public var orderings: [DisplayOption<TaskOrdering>] {
        Self.options(TaskOrdering.allCases, current: settings.query.ordering ?? Choice(.manual), name: \.name)
    }

    public func select(ordering: DisplayOption<TaskOrdering>) {
        settings.query.ordering = ordering.value == Choice(.manual) ? nil : ordering.value
    }

    /// Which closed Tasks the view shows; those a later version knows count as the default.
    public var closedTasksShown: ClosedTasks { settings.query.closed?.known ?? .week }

    /// How long completed and canceled Tasks show.
    public var closedTasks: [DisplayOption<ClosedTasks>] {
        Self.options(ClosedTasks.allCases, current: settings.query.closed ?? Choice(.week), name: \.name)
    }

    public func select(closedTasks: DisplayOption<ClosedTasks>) {
        settings.query.closed = closedTasks.value == Choice(.week) ? nil : closedTasks.value
    }

    // MARK: Properties on rows and cards

    /// What rows and cards can show besides the title, in order. A property that is not set on a Task never shows.
    /// One that no Project of the view uses is left out.
    public var visibleProperties: [DisplayOption<VisibleProperty>] {
        VisibleProperty.allCases.filter(isUsed).map {
            DisplayOption(value: Choice($0), name: $0.name, isSelected: settings.shows($0))
        }
    }

    public func toggle(_ property: VisibleProperty) {
        settings.set(property, isShown: !settings.shows(property))
    }

    // MARK: Inside

    private func isUsed(_ visible: VisibleProperty) -> Bool {
        visible.property.map(isUsed) ?? true
    }

    /// Whether a Project of the view uses the property, for one that Projects switch on.
    private func isUsed(_ property: TaskProperty) -> Bool {
        properties?[property]?.isUsed ?? (property.definition.isUsed == nil)
    }

    private var offeredGroupings: [TaskGrouping] { TaskGrouping.allCases.filter { isUsed($0.property) } }

    private static func none<Value>(isSelected: Bool) -> DisplayOption<Value> {
        DisplayOption(value: nil, name: "None", isSelected: isSelected)
    }

    private static func options<Value>(
        _ values: [Value], current: Choice<Value>?, name: (Value) -> String
    ) -> [DisplayOption<Value>] {
        var options = values.map {
            DisplayOption(value: Choice($0), name: name($0), isSelected: Choice($0) == current)
        }
        if let current, !options.contains(where: \.isSelected) {
            options.append(DisplayOption(
                value: current, name: current.known.map(name) ?? current.rawValue, isSelected: true))
        }
        return options
    }
}

extension TaskGrouping {
    public var name: String { property.definition.name }

    /// Whether groups of it can be divided by `other`. A Status has one category, and Statuses of several
    /// Projects are grouped by category anyway, so the two never go together.
    func canBeDivided(by other: TaskGrouping) -> Bool {
        let statusLike: Set<TaskProperty> = [.status, .statusCategory]
        return other != self && !statusLike.isSuperset(of: [property, other.property])
    }
}

extension TaskOrdering {
    /// The name shown to the user.
    public var name: String {
        switch self {
        case .manual: "Manual"
        case .priority: "Priority"
        case .deadline: "Deadline"
        case .plannedDate: "Planned date"
        case .created: "Created"
        case .updated: "Updated"
        case .status: "Status"
        }
    }
}

extension ClosedTasks {
    /// Says how many closed Tasks a view leaves out, e.g. "3 Tasks completed more than a week ago"; nil for none.
    /// - Parameter category: of the group they are in; nil when it has Tasks of several.
    public func note(leavingOut count: Int, of category: StatusCategory?) -> String? {
        guard count > 0 else { return nil }
        let tasks = count == 1 ? "Task" : "Tasks"
        let closed = switch category {
        case .completed: "completed"
        case .canceled: "canceled"
        case .backlog, .unstarted, .started, nil: "closed"
        }
        return switch self {
        case .day: "\(count) \(tasks) \(closed) more than a day ago"
        case .week: "\(count) \(tasks) \(closed) more than a week ago"
        case .month: "\(count) \(tasks) \(closed) more than a month ago"
        case .hidden, .all: "\(count) \(closed) \(tasks) not shown"
        }
    }

    /// The name shown to the user.
    public var name: String {
        switch self {
        case .day: "Past day"
        case .week: "Past week"
        case .month: "Past month"
        case .all: "All"
        case .hidden: "None"
        }
    }
}
