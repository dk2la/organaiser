/// Everything the user can set on a view: the filters they added and the display options. It is one value, so a
/// Saved view stores it in one field.
///
/// It can be stored by one version of the app and changed by an older one: whatever is not set has a default,
/// and names (`Choice`) and fields (`UnknownFields`) added by a later version are kept. A new setting is a new
/// optional field here or in `ViewQuery`; never change the type or meaning of one.
public struct ViewSettings: Hashable, Sendable {
    /// Which Tasks, in which groups and in which order. The filter has only what the user added: what the view
    /// starts with, e.g. its Project, is not part of the settings (see `query(within:)`).
    public var query: ViewQuery
    /// nil is a list.
    public var layout: Choice<ViewLayout>?
    /// The properties the user switched on although a view hides them by default, and the other way round.
    /// Only differences are stored, so a property added later appears in old views as its default says.
    private var shownProperties: [Choice<VisibleProperty>]?
    private var hiddenProperties: [Choice<VisibleProperty>]?
    private var unknownFields = UnknownFields()

    public init(query: ViewQuery = ViewQuery(), layout: ViewLayout? = nil) {
        self.query = query
        self.layout = layout.map { Choice($0) }
    }
}

extension ViewSettings {
    /// Whether rows and cards show the property.
    public func shows(_ property: VisibleProperty) -> Bool {
        let name = Choice(property)
        if hiddenProperties?.contains(name) ?? false { return false }
        return property.isShownByDefault || shownProperties?.contains(name) ?? false
    }

    /// The names of the properties the user chose to show or to hide.
    var visiblePropertyNames: [Choice<VisibleProperty>] { (shownProperties ?? []) + (hiddenProperties ?? []) }

    public mutating func set(_ property: VisibleProperty, isShown: Bool) {
        let name = Choice(property)
        var shown = (shownProperties ?? []).filter { $0 != name }
        var hidden = (hiddenProperties ?? []).filter { $0 != name }
        if isShown != property.isShownByDefault {
            if isShown { shown.append(name) } else { hidden.append(name) }
        }
        shownProperties = shown.isEmpty ? nil : shown
        hiddenProperties = hidden.isEmpty ? nil : hidden
    }
}

extension ViewSettings: ArgumentsDescribing {
    public static let argumentDescriptions = [
        "query": "Which Tasks, in which groups and in which order; omit for every Task in one group.",
        "layout": "list (default) or board. A board has a column per group, by default per Status.",
        "shownProperties": "Properties to show on rows and cards that are hidden by default, e.g. project.",
        "hiddenProperties": "Properties not to show on rows and cards that show by default."
    ]
}

extension ViewSettings: Codable {
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case query, layout, shownProperties, hiddenProperties
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        query = try container.decodeIfPresent(ViewQuery.self, forKey: .query) ?? ViewQuery()
        layout = try container.decodeIfPresent(Choice<ViewLayout>.self, forKey: .layout)
        shownProperties = try container.decodeIfPresent([Choice<VisibleProperty>].self, forKey: .shownProperties)
        hiddenProperties = try container.decodeIfPresent([Choice<VisibleProperty>].self, forKey: .hiddenProperties)
        unknownFields = try UnknownFields(in: decoder, besides: CodingKeys.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(query, forKey: .query)
        try container.encodeIfPresent(layout, forKey: .layout)
        try container.encodeIfPresent(shownProperties, forKey: .shownProperties)
        try container.encodeIfPresent(hiddenProperties, forKey: .hiddenProperties)
        try unknownFields.encode(to: encoder)
    }
}

extension ViewSettings {
    /// What to ask `ListTasks` for. `base` is what the view starts with, e.g. its Project: a Task has to pass
    /// both. A board has columns, so without a grouping it is grouped by Status, and it shows empty ones.
    public func query(within base: TaskFilter? = nil) -> ViewQuery {
        var result = query
        if let base { result.filter = .every(of: [base] + (query.filter.map { [$0] } ?? [])) }
        result.grouping = effectiveGrouping
        result.showsEmptyGroups = effectiveShowsEmptyGroups
        return result
    }

    /// The layout to show; one from a later version shows as a list.
    public var effectiveLayout: ViewLayout { layout?.known ?? .list }

    var effectiveGrouping: Choice<TaskGrouping>? {
        query.grouping ?? (effectiveLayout == .board ? TaskGrouping(.status).map { Choice($0) } : nil)
    }

    var effectiveShowsEmptyGroups: Bool { query.showsEmptyGroups ?? showsEmptyGroupsByDefault }

    var showsEmptyGroupsByDefault: Bool { effectiveLayout == .board }
}

extension ViewSettings {
    /// Whether both show the same: it makes no difference whether a default is stored or left out, nor in which
    /// order properties were switched on.
    func isSame(as other: ViewSettings) -> Bool { withoutDefaults == other.withoutDefaults }

    private var withoutDefaults: ViewSettings {
        var result = self
        result.query.showsEmptyGroups = effectiveShowsEmptyGroups == showsEmptyGroupsByDefault
            ? nil : effectiveShowsEmptyGroups
        if layout?.known == .list { result.layout = nil }
        if query.ordering?.known == .manual { result.query.ordering = nil }
        if query.closed?.known == .week { result.query.closed = nil }
        result.query.filter = query.filter?.withoutDefaults
        result.shownProperties = Self.sorted(shownProperties)
        result.hiddenProperties = Self.sorted(hiddenProperties)
        return result
    }

    private static func sorted(_ names: [Choice<VisibleProperty>]?) -> [Choice<VisibleProperty>]? {
        names.flatMap { $0.isEmpty ? nil : $0.sorted { $0.rawValue < $1.rawValue } }
    }
}

private extension TaskFilter {
    /// nil when it lets every Task pass.
    var withoutDefaults: TaskFilter? {
        var result = TaskFilter(conditions: conditions ?? [], groups: groups ?? [])
        guard result != TaskFilter() else { return nil }
        result.conditions = result.conditions?.map { condition in
            var condition = condition
            if condition.values?.isEmpty ?? false { condition.values = nil }
            return condition
        }
        result.match = match?.known == .all ? nil : match
        return result
    }
}

/// How a view lays out its Tasks.
public enum ViewLayout: String, Hashable, Codable, Sendable, CaseIterable {
    case list
    case board
}

/// Something rows and cards show about a Task besides its title, which each view can switch on and off: the Task
/// key, how much of its subtasks is done, or a property that has a value to show.
public struct VisibleProperty: RawRepresentable, CaseIterable, Hashable, Sendable, Identifiable {
    /// The Task key. It is not a property to filter by (`text` finds it).
    public static let taskKey = VisibleProperty(property: nil, rawValue: "taskKey")
    /// How much of its subtasks is done.
    public static let subtasks = VisibleProperty(property: nil, rawValue: "subtasks")

    /// nil for what is not a property to filter by.
    public let property: TaskProperty?
    /// Stored in Saved views: never change it.
    public let rawValue: String

    private init(property: TaskProperty?, rawValue: String) {
        self.property = property
        self.rawValue = rawValue
    }

    /// nil for a property that rows never show.
    public init?(_ property: TaskProperty) {
        guard property.definition.visibility != .never else { return nil }
        self.init(property: property, rawValue: property.rawValue)
    }

    public init?(rawValue: String) {
        if let own = [Self.taskKey, .subtasks].first(where: { $0.rawValue == rawValue }) {
            self = own
        } else {
            guard let property = TaskProperty(rawValue: rawValue) else { return nil }
            self.init(property)
        }
    }

    public var id: String { rawValue }
    public var name: String {
        switch property {
        case .relation: "Blocked"  // Of the Relations only this one shows.
        case let property?: property.definition.name
        case nil: self == .subtasks ? "Subtasks" : "Task key"
        }
    }

    var isShownByDefault: Bool { property.map { $0.definition.visibility == .shown } ?? true }

    public static var allCases: [VisibleProperty] {
        [.taskKey] + TaskProperty.allCases.compactMap { VisibleProperty($0) } + [.subtasks]
    }
}
