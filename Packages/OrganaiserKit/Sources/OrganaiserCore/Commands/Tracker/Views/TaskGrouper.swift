/// Divides the Tasks of a view into groups by one property after the other.
struct TaskGrouper {
    let context: ViewContext
    let filter: FilterMatcher
    let showsEmptyGroups: Bool

    /// The groups of `shown`, which keeps its order in every group. `hidden` are the closed Tasks to count only.
    func groups(of shown: [Task], hidden: [Task], by properties: ArraySlice<TaskProperty>) -> [TaskGroup] {
        groups(of: shown, hidden: hidden, by: properties.compactMap { Level($0, in: context) }[...])
    }

    /// The groups by `property` alone that have Tasks, with their counts but without the Tasks.
    func totals(of shown: [Task], hidden: [Task], by property: TaskProperty) -> [TaskGroup] {
        groups(of: shown, hidden: hidden, by: [property]).compactMap { group in
            guard !group.tasks.isEmpty else { return nil }
            var group = group
            group.tasks = []
            return group
        }
    }

    private func groups(of shown: [Task], hidden: [Task], by levels: ArraySlice<Level>) -> [TaskGroup] {
        guard let level = levels.first else {
            return [TaskGroup(
                property: nil, value: nil, name: "", count: shown.count,
                points: context.state.points(of: shown), hiddenClosedCount: hidden.count, tasks: shown, subgroups: nil)]
        }
        let shownByValue = Self.divide(shown, by: level.ids)
        let hiddenByValue = Self.divide(hidden, by: level.ids)
        let rest = levels.dropFirst()
        return values(of: level, in: shownByValue).map { value in
            let tasks = shownByValue[value.id] ?? []
            let hidden = hiddenByValue[value.id] ?? []
            return TaskGroup(
                property: level.property, value: value.id, name: value.name, count: tasks.count,
                points: context.state.points(of: tasks), hiddenClosedCount: hidden.count,
                tasks: rest.isEmpty ? tasks : [],
                subgroups: rest.isEmpty ? nil : groups(of: tasks, hidden: hidden, by: rest))
        }
    }

    /// The values that get a group, in order: those with Tasks, and the empty ones to show.
    private func values(of level: Level, in tasks: [String?: [Task]]) -> [GroupValue] {
        guard level.hasOptions else {
            // Days written as YYYY-MM-DD sort by time. There is no list of all days, so none is shown empty.
            let days = tasks.keys.compactMap(\.self).sorted().map { GroupValue(id: $0, name: $0) }
            return days + level.values.filter { tasks[$0.id] != nil || showsEmpty($0) }
        }
        // There can be many more values than there are in one group, such as the milestones of all epics.
        guard showsEmptyGroups else {
            return tasks.keys.compactMap { level.places[$0] }.sorted().map { level.values[$0] }
        }
        return level.values.filter { tasks[$0.id] != nil || showsEmpty($0) }
    }

    /// An empty group that the filter rules out is never shown.
    private func showsEmpty(_ value: GroupValue) -> Bool {
        showsEmptyGroups && value.isShownEmpty && filter.canMatch(value.known)
    }

    private struct GroupValue {
        var id: String?
        var name: String
        var isShownEmpty = true
        /// What a Task in the group has for this property, and for others that follow from it.
        var known: [TaskProperty: [String]] = [:]
    }

    /// A property to group by with its values, looked up once for all the groups that it divides.
    private struct Level {
        let property: TaskProperty
        /// Whether `values` has all there can be. For days it is only the one for Tasks without a day.
        let hasOptions: Bool
        /// In order, the one for Tasks without a value last.
        let values: [GroupValue]
        /// Where each value stands in `values`.
        let places: [String?: Int]
        /// The values of a Task; nil stands for none.
        let ids: (Task) -> [String?]

        /// nil for a property whose values are free text: it makes no groups.
        init?(_ property: TaskProperty, in context: ViewContext) {
            let definition = property.definition
            var values: [GroupValue] = []
            switch definition.values {
            case .options(_, let own, let all):
                values = all(context).map { option in
                    GroupValue(
                        id: option.id, name: option.name, isShownEmpty: option.isShownEmpty,
                        known: option.implied.merging([property: [option.id]]) { _, own in own })
                }
                let known = Set(values.map(\.id))
                ids = { task in
                    let ids = own(task, context).filter(known.contains)
                    return ids.isEmpty ? [nil] : ids
                }
                hasOptions = true
            case .day(let day):
                ids = { [day($0, context)?.description] }
                hasOptions = false
            case .text:
                return nil
            }
            if let name = definition.nameOfNone {
                values.append(GroupValue(id: nil, name: name, known: [property: []]))
            }
            self.property = property
            self.values = values
            places = Dictionary(values.enumerated().map { ($1.id, $0) }) { first, _ in first }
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
