import Foundation

/// What a view can be filtered, grouped and shown by, with the values to choose from: for the filter bar and its
/// menus. It is not in `CommandCatalog`: an Agent gets the same from the arguments of `list_tasks`, `list_projects`
/// and `list_statuses`.
public struct ListTaskProperties: Query {
    public static let name = "list_task_properties"

    /// What the view starts with, e.g. its Project; only values that Tasks passing it can have are offered.
    public var base: TaskFilter?

    public init(within base: TaskFilter? = nil) {
        self.base = base
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> TaskPropertyList {
        var view = ViewContext(context)
        let filter = try FilterMatcher(base, in: view)
        view.narrow(to: filter)
        let everything = ViewContext(context, includingTrash: true)
        return TaskPropertyList(
            today: view.today, locale: context.locale,
            properties: TaskProperty.allCases.map { Self.info($0, in: view, everything: everything, filter: filter) })
    }

    private static func info(
        _ property: TaskProperty, in view: ViewContext, everything: ViewContext, filter: FilterMatcher
    ) -> TaskPropertyInfo {
        let definition = property.definition
        var info = TaskPropertyInfo(
            property: property, name: definition.name, nameOfNone: definition.nameOfNone, kind: .text,
            operators: definition.operators)
        info.isUsed = definition.isUsed?(view) ?? true
        switch definition.values {
        case .options(_, _, let all):
            info.kind = .options
            info.options = all(view).filter { option in
                filter.canMatch(option.implied.merging([property: [option.id]]) { _, own in own })
            }
            let offered = Set(info.options.map(\.id))
            info.otherOptions = all(everything).filter { !offered.contains($0.id) }
            let relative = definition.relative?(view) ?? []
            if info.isUsed { info.relativeOptions = relative } else { info.otherOptions += relative }
            info.canBeUnset = definition.nameOfNone != nil && filter.canMatch([property: []])
        case .day:
            info.kind = .day
            info.options = RelativeDay.allCases.map { PropertyOption(value: $0.rawValue, name: $0.name) }
            info.canBeUnset = definition.nameOfNone != nil
        case .text:
            break
        }
        return info
    }
}

/// The properties of Tasks as `ListTaskProperties` returns them.
public struct TaskPropertyList: Hashable, Sendable {
    /// The current day in the user's time zone.
    public var today: Day
    /// How the user writes dates.
    public var locale: Locale
    public var properties: [TaskPropertyInfo]

    public subscript(property: TaskProperty) -> TaskPropertyInfo? {
        properties.first { $0.property == property }
    }
}

/// A property of Tasks and the values a filter can compare it with.
public struct TaskPropertyInfo: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// Some of `options`.
        case options
        /// Days as YYYY-MM-DD, or the relative ones in `options`.
        case day
        /// Words and phrases.
        case text
    }

    public var property: TaskProperty
    public var name: String
    /// What Tasks without a value are called, e.g. "No priority"; nil when every Task has one.
    public var nameOfNone: String?
    public var kind: Kind
    /// The operators that make sense, the usual one first.
    public var operators: [FilterOperator]
    /// The values to offer, in the order of groups.
    public var options: [PropertyOption] = []
    /// Values that Tasks of this view cannot have, e.g. of Projects in Trash. They are not offered; a stored
    /// filter can still refer to them.
    public var otherOptions: [PropertyOption] = []
    /// Values to offer before the others that move with the time, such as the current sprint. No Task or group has
    /// one of them; a filter takes them.
    public var relativeOptions: [PropertyOption] = []
    /// Whether a Task of the view can be without a value.
    public var canBeUnset = false

    /// Whether Tasks of the view can have it at all: false for estimates where no Project uses them. Then nothing about
    /// the property is shown.
    public var isUsed = true

    /// Every value a filter can have.
    var allOptions: [PropertyOption] { relativeOptions + options + otherOptions }

    /// Whether Tasks of the view can differ in it, so that filtering by it makes sense.
    var isWorthFiltering: Bool { isUsed && (kind != .options || options.count + (canBeUnset ? 1 : 0) > 1) }
}
