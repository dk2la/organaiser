import Foundation

/// A filter with its values looked up, ready to test many Tasks.
indirect enum FilterMatcher {
    case condition(TaskProperty, ConditionTest)
    case all([FilterMatcher])
    case any([FilterMatcher])

    /// Fails when the filter has something this version does not know or a condition makes no sense.
    init(_ filter: TaskFilter?, in context: ViewContext) throws(CommandError) {
        guard let filter else {
            self = .all([])
            return
        }
        var parts: [FilterMatcher] = []
        for condition in filter.conditions ?? [] {
            let property = try condition.property.required(in: "filter") { "Tasks have no property “\($0)”." }
            parts.append(.condition(property, try ConditionTest(condition, on: property, in: context)))
        }
        for group in filter.groups ?? [] {
            let matcher = try FilterMatcher(group, in: context)
            if !matcher.isEmpty { parts.append(matcher) }
        }
        let match = try filter.match?.required(in: "filter") { "A filter cannot match “\($0)”." }
        self = match == .any && !parts.isEmpty ? .any(parts) : .all(parts)
    }

    private var isEmpty: Bool {
        if case .all(let parts) = self { parts.isEmpty } else { false }
    }

    func matches(_ task: Task) -> Bool {
        switch self {
        case .condition(_, let test): test.matches(task)
        case .all(let parts): parts.allSatisfy { $0.matches(task) }
        case .any(let parts): parts.contains { $0.matches(task) }
        }
    }

    /// Whether a Task can pass that has these ids for some properties, whatever its other properties are. Of a
    /// property with several values the Task may have others too, unless it is known to have none.
    func canMatch(_ known: [TaskProperty: [String]]) -> Bool {
        switch self {
        case .condition(let property, let test):
            known[property].map(test.matches(ids:)) ?? true
                && known[.project].map(test.matches(projects:)) ?? true
        case .all(let parts): parts.allSatisfy { $0.canMatch(known) }
        case .any(let parts): parts.contains { $0.canMatch(known) }
        }
    }
}

/// One condition with its values looked up.
struct ConditionTest {
    private let test: (Task) -> Bool
    /// The test on the ids alone, empty when the property is not set; nil when only a Task can tell.
    private let idTest: (([String]) -> Bool)?
    /// The ids of the Projects that Tasks passing it are from, "" for no Project; nil when they can be from any.
    private let projects: Set<String>?

    func matches(_ task: Task) -> Bool { test(task) }

    func matches(ids: [String]) -> Bool { idTest?(ids) ?? true }

    /// Whether a Task of this Project can pass, given as the ids of the property Project: empty for no Project.
    func matches(projects ids: [String]) -> Bool {
        projects.map { !$0.isDisjoint(with: ids.isEmpty ? [""] : ids) } ?? true
    }

    init(
        _ condition: TaskCondition, on property: TaskProperty, in context: ViewContext
    ) throws(CommandError) {
        let definition = property.definition
        let comparison = try condition.operator.required(in: "filter", among: definition.operators) {
            "\(definition.name) cannot be compared with “\($0)”."
        }
        let values = condition.values ?? []
        if values.isEmpty, comparison.valueCount != .zero {
            throw .validation(field: "filter", message: "The condition on \(definition.name) needs a value.")
        }
        switch definition.values {
        case .options(let isList, let ids, let all):
            let wanted = comparison.valueCount == .zero
                ? [] : try Self.ids(for: values, among: all(context), of: definition, in: context)
            let idTest = Self.idTest(comparison, wanted)
            projects = comparison == .isOneOf
                ? definition.projects?(wanted.reduce(into: []) { $0.formUnion($1) }, context) : nil
            // With other values besides these a Task can still pass, but for the operators that rule values out.
            self.idTest = isList && !comparison.isNegative ? { !$0.isEmpty || idTest($0) } : idTest
            test = { idTest(ids($0, context)) }
        case .day(let day):
            let ranges = comparison.valueCount == .zero ? [] : try values.map { value throws(CommandError) in
                try Self.days(value, in: context)
            }
            if comparison.valueCount == .one, ranges.count != 1 {
                throw .validation(field: "filter", message: """
                    The condition on \(definition.name) with “\(comparison.rawValue)” needs exactly one value.
                    """)
            }
            projects = nil
            // Of a day only "not set" can be known without a Task.
            idTest = { !$0.isEmpty || Self.compare(nil, comparison, ranges) }
            test = { Self.compare(day($0, context), comparison, ranges) }
        case .text(let contains):
            projects = nil
            idTest = nil
            test = { task in
                switch comparison {
                case .includesAll: values.allSatisfy { contains(task, $0) }
                case .includesNone: !values.contains { contains(task, $0) }
                default: values.contains { contains(task, $0) }
                }
            }
        }
    }

    // MARK: Comparing

    /// `wanted` has the ids each value stands for.
    private static func idTest(_ comparison: FilterOperator, _ wanted: [Set<String>]) -> ([String]) -> Bool {
        let any = wanted.reduce(into: Set<String>()) { $0.formUnion($1) }
        return switch comparison {
        case .hasNone: { $0.isEmpty }
        case .hasAny: { !$0.isEmpty }
        case .isNot, .includesNone: { any.isDisjoint(with: $0) }
        case .includesAll: { ids in wanted.allSatisfy { !$0.isDisjoint(with: ids) } }
        case .isOneOf, .includesAny, .before, .after: { !any.isDisjoint(with: $0) }
        }
    }

    private static func compare(_ day: Day?, _ comparison: FilterOperator, _ ranges: [ClosedRange<Day>]) -> Bool {
        guard let day else { return comparison == .hasNone || comparison == .isNot }
        return switch comparison {
        case .hasNone: false
        case .hasAny: true
        case .isNot: !ranges.contains { $0.contains(day) }
        case .before: ranges.allSatisfy { day < $0.lowerBound }
        case .after: ranges.allSatisfy { day > $0.upperBound }
        default: ranges.contains { $0.contains(day) }
        }
    }

    // MARK: Values

    /// The ids each value stands for. A name can stand for several (a Status in every Project); the id of a
    /// record that is gone stands for nothing, so a stored view keeps working.
    private static func ids(
        for values: [String], among options: [PropertyOption], of property: TaskPropertyDefinition,
        in context: ViewContext
    ) throws(CommandError) -> [Set<String>] {
        var result: [Set<String>] = []
        let relative = property.relative?(context) ?? []
        for value in values {
            let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if let option = relative.options(for: value).first {
                result.append(Set(option.standsFor))
                continue
            }
            let found = options.options(for: value)
            if found.isEmpty, let id = property.lookUp?.find(value, context) {
                result.append([id])
                continue
            }
            guard !found.isEmpty || property.takesAnyValue || UUID(uuidString: value) != nil else {
                var message = "There is no \(property.name) “\(value)”."
                var keys: [String] = []
                for option in options where !keys.contains(option.key) { keys.append(option.key) }
                if let hint = property.lookUp?.hint {
                    message += " " + hint
                } else if !keys.isEmpty { message += " Use one of: \(keys.joined(separator: ", "))." }
                throw .validation(field: "filter", message: message)
            }
            result.append(Set(found.map(\.id)))
        }
        return result
    }

    private static func days(_ value: String, in context: ViewContext) throws(CommandError) -> ClosedRange<Day> {
        if let relative = RelativeDay(rawValue: value) {
            return relative.days(today: context.today, firstWeekday: context.firstWeekday)
        }
        guard let day = Day(value), day.isValid else {
            throw .validation(field: "filter", message: """
                “\(value)” is not a day. Write it as YYYY-MM-DD or use one of: \
                \(RelativeDay.allCases.map(\.rawValue).joined(separator: ", ")).
                """)
        }
        return day...day
    }
}

extension Choice {
    /// The value, or an error on `field` that starts with `problem` and lists the values that can be used.
    func required(
        in field: String, among allowed: [Value] = Array(Value.allCases), _ problem: (String) -> String
    ) throws(CommandError) -> Value {
        guard let value = allowed.first(where: { $0.rawValue == rawValue }) else {
            let names = allowed.map(\.rawValue).joined(separator: ", ")
            throw .validation(field: field, message: "\(problem(rawValue)) Use one of: \(names).")
        }
        return value
    }
}
