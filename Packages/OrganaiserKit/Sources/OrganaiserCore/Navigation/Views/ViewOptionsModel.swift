import Foundation
import Observation

/// The filter bar and the display options of one view, on the Mac and the iPhone. It changes `settings`; the
/// screen runs `query` whenever that changes and calls `load()` when it appears and when the Tracker data changes.
@MainActor
@Observable
public final class ViewOptionsModel {
    /// One condition being edited. It keeps the values that its operator does not take, so that going from "is"
    /// to "is before" and back loses nothing while the menu is open.
    struct Condition {
        let id: Int
        var property: Choice<TaskProperty>
        var `operator`: Choice<FilterOperator>
        var values: [String]

        /// The condition with the values its operator takes.
        var condition: TaskCondition {
            var result = TaskCondition(.text, .includesAny)
            result.property = property
            result.operator = `operator`
            let taken = switch self.operator.known?.valueCount {
            case .zero: 0
            case .one: 1
            case .any, nil: values.count
            }
            result.values = taken == 0 ? nil : Array(values.prefix(taken))
            return result
        }

        /// Whether it needs a value and has none. What only a later version knows is taken as it is.
        var isIncomplete: Bool {
            guard property.known != nil, let known = self.operator.known else { return false }
            return known.valueCount != .zero && values.isEmpty
        }
    }

    private struct Group {
        let id: Int
        var filter: TaskFilter
    }

    /// What the view starts with, e.g. its Project. It is not part of the filter bar and cannot be removed there.
    public let base: TaskFilter?
    /// What the user set; a Saved view stores it as it is.
    public internal(set) var settings: ViewSettings {
        didSet { if settings != oldValue { onChange?(settings) } }
    }
    /// Called with the settings whenever they change.
    @ObservationIgnored var onChange: ((ViewSettings) -> Void)?
    /// The properties and values to choose from; nil until loaded.
    public private(set) var properties: TaskPropertyList?
    /// The last error, user-facing English.
    public private(set) var errorMessage: String?

    /// nil is all. The filter does not hold it while no condition has a value.
    private var matching: Choice<TaskFilter.Match>?
    private(set) var edited: [Condition] = []
    private var groups: [Group] = []
    private var lastID = 0
    let commands: CommandLayer

    public init(commands: CommandLayer, base: TaskFilter? = nil, settings: ViewSettings = ViewSettings()) {
        self.commands = commands
        self.base = base
        self.settings = settings
        readFilter()
    }

    /// Shows other settings, e.g. to reset a Saved view.
    public func show(_ settings: ViewSettings) {
        self.settings = settings
        readFilter()
    }

    /// What to ask `ListTasks` for.
    public var query: ViewQuery { settings.query(within: base) }

    /// The settings with what the view starts with as part of the filter: they show the same on their own.
    var wholeSettings: ViewSettings {
        guard let base else { return settings }
        var result = settings
        result.query.filter = .every(of: [base] + (settings.query.filter.map { [$0] } ?? []))
        return result
    }

    /// Reads the names and values the menus offer. The filter stays as it is when a record in it is gone.
    public func load() async {
        do {
            properties = try await commands.execute(ListTaskProperties(within: base), as: .user)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Keeps `properties` up to date while a screen shows names from it, until the calling task is cancelled.
    public func followUpdates() async {
        let updates = await commands.updates()
        await load()
        for await _ in updates { await load() }
    }

    // MARK: Reading the filter

    /// The conditions, in order.
    public var conditions: [FilterSentence] {
        edited.map { wording.sentence(for: $0.condition, id: $0.id, isIncomplete: $0.isIncomplete) }
    }

    /// The groups of conditions inside the filter, shown after the conditions.
    public var conditionGroups: [FilterGroupSentence] {
        groups.map { FilterGroupSentence(id: $0.id, text: wording.text(of: $0.filter)) }
    }

    public var hasFilter: Bool { !edited.isEmpty || !groups.isEmpty }

    /// Whether a Task has to pass all conditions or any one of them; nil for a way only a later version knows.
    public var match: TaskFilter.Match? {
        matching.map(\.known) ?? .all
    }

    /// Whether it makes a difference how the conditions are matched.
    public var hasSeveralConditions: Bool { edited.count + groups.count > 1 }

    /// The operators a condition can have, named for the number of its values.
    public func operators(for id: FilterSentence.ID) -> [FilterOperatorOption] {
        guard let condition = condition(id), let info = info(of: condition) else { return [] }
        let current = condition.operator.known
        // With one value "any of" and "all of" are the same, so only one of them is offered.
        let twin: FilterOperator = current == .includesAll ? .includesAny : .includesAll
        let count = condition.values.count
        return info.operators.filter { count > 1 || $0 != twin }.map {
            FilterOperatorOption(
                operator: $0, name: $0.name(valueCount: $0.valueCount == .any ? count : 0), isSelected: $0 == current)
        }
    }

    // MARK: Changing the filter

    public func setMatch(_ match: TaskFilter.Match) {
        matching = match == .all ? nil : Choice(match)
        settings.query.filter?.match = matching
    }

    /// Adds a condition without a value; it has no effect until it gets one. If the filter already compares the
    /// property with a list of values that can grow, that condition is returned instead: "Priority is Urgent" and
    /// "Priority is High" together would match nothing.
    @discardableResult
    public func addCondition(on property: TaskProperty) -> FilterSentence.ID? {
        guard let info = properties?[property], let usual = info.operators.first else { return nil }
        if info.kind == .options, let same = edited.first(where: {
            $0.property.known == property && $0.operator.known == usual
        }) { return same.id }
        lastID += 1
        edited.append(Condition(id: lastID, property: Choice(property), operator: Choice(usual), values: []))
        return lastID
    }

    /// Changes the property and keeps the rest as far as it fits: the operator when the property has it or one
    /// like it, the values only from one day to another.
    public func setProperty(_ property: TaskProperty, for id: FilterSentence.ID) {
        guard let info = properties?[property] else { return }
        change(id) { condition in
            guard let old = condition.property.known, old != property else { return }
            if properties?[old]?.kind != .day || info.kind != .day { condition.values = [] }
            condition.property = Choice(property)
            if let current = condition.operator.known, !info.operators.contains(current) {
                let alike = info.operators.first {
                    $0.isNegative == current.isNegative && $0.valueCount == current.valueCount
                }
                condition.operator = (alike ?? info.operators.first).map { Choice($0) } ?? condition.operator
            }
        }
    }

    /// Changes the operator. One that takes a single value uses the first; one that takes none, no value.
    public func setOperator(_ operator: FilterOperator, for id: FilterSentence.ID) {
        change(id) { condition in
            guard info(of: condition)?.operators.contains(`operator`) ?? false else { return }
            condition.operator = Choice(`operator`)
        }
    }

    /// Adds the value to the condition, or removes it. With an operator for a single value it replaces the value,
    /// and with one for none the condition compares with the value from now on.
    public func toggle(_ value: String, for id: FilterSentence.ID) {
        change(id) { condition in
            guard let info = info(of: condition), let current = condition.operator.known else { return }
            switch current.valueCount {
            case .one:
                condition.values = [value]
            case .zero:
                condition.operator = info.operators.first.map { Choice($0) } ?? condition.operator
                condition.values = [value]
            case .any:
                let others = Self.values(condition.values, without: value, in: info)
                condition.values = others ?? condition.values + [value]
            }
        }
    }

    /// "No priority" in the menu of values: Tasks without a value, or, when the condition leaves out its values,
    /// Tasks with one. Again, it goes back to the values.
    func toggleNoValue(for id: FilterSentence.ID) {
        change(id) { condition in
            guard let info = info(of: condition), let current = condition.operator.known else { return }
            let new = switch current {
            case .hasNone: info.operators.first
            case .hasAny: info.operators.first(where: \.isNegative)
            default: current.isNegative ? FilterOperator.hasAny : .hasNone
            }
            if let new, info.operators.contains(new) { condition.operator = Choice(new) }
        }
    }

    public func removeCondition(_ id: FilterSentence.ID) {
        edited.removeAll { $0.id == id }
        writeFilter()
    }

    public func removeGroup(_ id: FilterGroupSentence.ID) {
        groups.removeAll { $0.id == id }
        writeFilter()
    }

    /// Removes everything the user filters by. What the view starts with stays.
    public func clearFilter() {
        edited = []
        groups = []
        writeFilter()
    }

    /// Ends editing: a condition that still has no value goes away. Call it when a menu closes.
    public func finishEditing() {
        edited.removeAll(where: \.isIncomplete)
        for index in edited.indices { edited[index].values = edited[index].condition.values ?? [] }
        writeFilter()
    }

    // MARK: Inside

    private var wording: FilterWording { FilterWording(list: properties) }

    func condition(_ id: FilterSentence.ID) -> Condition? {
        edited.first { $0.id == id }
    }

    func sentence(_ id: FilterSentence.ID) -> FilterSentence? {
        conditions.first { $0.id == id }
    }

    /// Whether the condition compares with the value already.
    func selected(_ value: String, in id: FilterSentence.ID) -> Bool {
        guard let condition = condition(id), let info = info(of: condition) else { return false }
        return Self.values(condition.values, without: value, in: info) != nil
    }

    /// What is known about the property of a condition.
    func info(of condition: Condition) -> TaskPropertyInfo? {
        condition.property.known.flatMap { properties?[$0] }
    }

    /// `values` without `value`, or nil when it is not among them. A value can be a name that stands for several
    /// options; the others then stay.
    private static func values(_ values: [String], without value: String, in info: TaskPropertyInfo) -> [String]? {
        guard info.kind == .options else {
            let rest = values.filter { $0.caseInsensitiveCompare(value) != .orderedSame }
            return rest.count < values.count ? rest : nil
        }
        var isFound = false
        let rest = values.flatMap { stored -> [String] in
            let ids = (info.options + info.otherOptions).options(for: stored).map(\.id)
            guard stored == value || ids.contains(value) else { return [stored] }
            isFound = true
            return ids.filter { $0 != value }
        }
        return isFound ? rest : nil
    }

    private func change(_ id: FilterSentence.ID, _ body: (inout Condition) -> Void) {
        guard let index = edited.firstIndex(where: { $0.id == id }) else { return }
        body(&edited[index])
        writeFilter()
    }

    private func readFilter() {
        let filter = settings.query.filter
        matching = filter?.match
        edited = (filter?.conditions ?? []).map { condition in
            lastID += 1
            return Condition(
                id: lastID, property: condition.property, operator: condition.operator,
                values: condition.values ?? [])
        }
        groups = (filter?.groups ?? []).map { group in
            lastID += 1
            return Group(id: lastID, filter: group)
        }
    }

    /// Conditions without a value are left out, so the stored filter can always be run.
    private func writeFilter() {
        var filter = TaskFilter(
            conditions: edited.filter { !$0.isIncomplete }.map(\.condition), groups: groups.map(\.filter))
        if !hasFilter { matching = nil }
        guard filter != TaskFilter() else {
            settings.query.filter = nil
            return
        }
        filter.match = matching
        settings.query.filter = filter
    }
}

/// An operator in the menu of a condition.
public struct FilterOperatorOption: Hashable, Sendable {
    public var `operator`: FilterOperator
    public var name: String
    public var isSelected: Bool
}
