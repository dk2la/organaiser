/// Divides the Tasks of a view into groups by one property after the other.
struct TaskGrouper {
    let context: ViewContext
    let filter: FilterMatcher
    let showsEmptyGroups: Bool

    /// The groups of `shown`, which keeps its order in every group. `hidden` are the closed Tasks to count only.
    func groups(of shown: [Task], hidden: [Task], by properties: ArraySlice<TaskProperty>) -> [TaskGroup] {
        guard let property = properties.first else {
            return [TaskGroup(
                property: nil, value: nil, name: "", count: shown.count, hiddenClosedCount: hidden.count,
                tasks: shown, subgroups: nil)]
        }
        let definition = property.definition
        let options: [PropertyOption]
        let shownByValue: [String?: [Task]]
        let hiddenByValue: [String?: [Task]]
        switch definition.values {
        case .options(_, let ids, let all):
            options = all(context)
            let known = Set(options.map(\.id))
            let values: (Task) -> [String?] = { task in
                let own = ids(task, context).filter(known.contains)
                return own.isEmpty ? [nil] : own
            }
            shownByValue = Self.divide(shown, by: values)
            hiddenByValue = Self.divide(hidden, by: values)
        case .day(let day):
            shownByValue = Self.divide(shown) { [day($0, context)?.description] }
            hiddenByValue = Self.divide(hidden) { [day($0, context)?.description] }
            // Days written as YYYY-MM-DD sort by time. There is no list of all days, so none is shown empty.
            options = shownByValue.keys.compactMap(\.self).sorted().map { PropertyOption(id: $0, name: $0) }
        case .text:
            return groups(of: shown, hidden: hidden, by: properties.dropFirst())
        }

        // What a Task in the group would have for this property, and for others that follow from it.
        var values: [(id: String?, name: String, known: [TaskProperty: [String]])] = options.map {
            ($0.id, $0.name, $0.implied.merging([property: [$0.id]]) { _, own in own })
        }
        if let name = definition.nameOfNone { values.append((nil, name, [property: []])) }
        return values.compactMap { value in
            let tasks = shownByValue[value.id] ?? []
            // An empty group that the filter rules out is never shown.
            guard !tasks.isEmpty || showsEmptyGroups && filter.canMatch(value.known) else { return nil }
            let hidden = hiddenByValue[value.id] ?? []
            let rest = properties.dropFirst()
            return TaskGroup(
                property: property, value: value.id, name: value.name, count: tasks.count,
                hiddenClosedCount: hidden.count, tasks: rest.isEmpty ? tasks : [],
                subgroups: rest.isEmpty ? nil : groups(of: tasks, hidden: hidden, by: rest))
        }
    }

    private static func divide(_ tasks: [Task], by values: (Task) -> [String?]) -> [String?: [Task]] {
        var result: [String?: [Task]] = [:]
        for task in tasks {
            for value in values(task) { result[value, default: []].append(task) }
        }
        return result
    }
}
