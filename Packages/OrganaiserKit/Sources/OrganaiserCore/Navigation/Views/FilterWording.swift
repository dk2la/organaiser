/// One condition of the filter bar as a sentence whose parts can be edited alone, e.g. "Priority" "is any of"
/// "Urgent", "High".
public struct FilterSentence: Hashable, Sendable, Identifiable {
    /// Stays the same while the condition is edited.
    public let id: Int
    /// nil for a property that only a later version knows: such a condition can only be removed.
    public var property: TaskProperty?
    public var propertyName: String
    public var operatorName: String
    /// Empty when the operator takes none, or none is chosen yet.
    public var values: [FilterValue]
    /// Whether a value is still to be chosen; the condition has no effect until then.
    public var isIncomplete: Bool

    /// The whole sentence, e.g. for VoiceOver.
    public var text: String {
        ([propertyName, operatorName] + (values.isEmpty ? [] : [values.map(\.text).joined(separator: ", ")]))
            .joined(separator: " ")
    }
}

/// A value in a condition, ready to show.
public struct FilterValue: Hashable, Sendable, Identifiable {
    /// The value as stored.
    public var id: String
    public var name: String
    /// Tells values with the same name apart, e.g. the Project of a Status, or says that a Project is in Trash.
    public var detail: String?
    public var icon: PropertyIcon?
    /// Whether the record it refers to is not there: deleted, or not synced to this device yet.
    public var isMissing = false

    var text: String { detail.map { "\(name) (\($0))" } ?? name }
}

/// A group of conditions inside the filter, which an Agent can make. The filter bar shows it and can remove it.
public struct FilterGroupSentence: Hashable, Sendable, Identifiable {
    public let id: Int
    /// e.g. "Project is not set or (Project is Work and Priority is Low)".
    public var text: String
}

/// Puts conditions into words.
struct FilterWording {
    /// nil until the names are loaded.
    let list: TaskPropertyList?

    func sentence(for condition: TaskCondition, id: Int, isIncomplete: Bool = false) -> FilterSentence {
        let property = condition.property.known
        let values = condition.values ?? []
        return FilterSentence(
            id: id, property: property,
            propertyName: property?.definition.name ?? condition.property.rawValue,
            operatorName: condition.operator.known?.name(valueCount: values.count) ?? condition.operator.rawValue,
            values: values.map { value(for: $0, of: property) },
            isIncomplete: isIncomplete)
    }

    func text(of group: TaskFilter) -> String {
        let conditions = (group.conditions ?? []).map { sentence(for: $0, id: 0).text }
        let groups = (group.groups ?? []).map { inner in
            let text = text(of: inner)
            return (inner.conditions ?? []).count + (inner.groups ?? []).count > 1 ? "(\(text))" : text
        }
        let word = switch group.match?.known {
        case .any: " or "
        case .all: " and "
        case nil: group.match.map { " \($0.rawValue) " } ?? " and "
        }
        return (conditions + groups.filter { !$0.isEmpty }).joined(separator: word)
    }

    private func value(for value: String, of property: TaskProperty?) -> FilterValue {
        guard let property else { return FilterValue(id: value, name: value) }
        guard let list, let info = list[property] else { return FilterValue(id: value, name: "…") }
        switch info.kind {
        case .text:
            return FilterValue(id: value, name: "“\(value)”")
        case .day, .options:
            let found = (info.options + info.otherOptions).options(for: value)
            if let option = found.first {
                // A name can stand for several values, e.g. a Status in every Project.
                return FilterValue(
                    id: value, name: option.name, detail: found.count == 1 ? option.detail : nil,
                    icon: option.icon ?? .property(property))
            }
            let icon = PropertyIcon.property(property)
            if info.kind == .day {
                let day = Day(value).flatMap { $0.isValid ? $0 : nil }
                return FilterValue(id: value, name: day?.name(today: list.today) ?? value, icon: icon)
            }
            // A value that is not a record is its own name.
            let definition = property.definition
            let name = definition.takesAnyValue || definition.isOwnName ? value : "Unknown \(info.name)"
            return FilterValue(id: value, name: name, icon: icon, isMissing: true)
        }
    }
}

extension TaskFilter.Match {
    /// The name shown to the user.
    public var name: String {
        switch self {
        case .all: "Match all filters"
        case .any: "Match any filter"
        }
    }
}

extension FilterOperator {
    /// The operator in a sentence with that many values: "is" one value, "is any of" several.
    func name(valueCount: Int) -> String {
        let hasSeveral = valueCount > 1
        return switch self {
        case .isOneOf: hasSeveral ? "is any of" : "is"
        case .isNot: hasSeveral ? "is not any of" : "is not"
        case .includesAny: hasSeveral ? "includes any of" : "includes"
        case .includesAll: hasSeveral ? "includes all of" : "includes"
        case .includesNone: hasSeveral ? "includes none of" : "does not include"
        case .before: "is before"
        case .after: "is after"
        case .hasNone: "is not set"
        case .hasAny: "is set"
        }
    }

    /// Whether it leaves out the Tasks with the values.
    var isNegative: Bool {
        switch self {
        case .isNot, .includesNone, .hasNone: true
        case .isOneOf, .includesAny, .includesAll, .before, .after, .hasAny: false
        }
    }
}
