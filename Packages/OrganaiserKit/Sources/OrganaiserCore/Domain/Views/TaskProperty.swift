/// A property of Tasks that views filter and group by.
///
/// To add one, add its case here and its `definition` below: conditions, groups, the values an Agent can give and
/// the argument schema follow from that. (Mention its operators and values in `TaskCondition.argumentDescriptions`;
/// if views can be ordered by it, add it to `TaskOrdering` too.) The raw value is stored in Saved views: never
/// change it.
public enum TaskProperty: String, Hashable, Codable, Sendable, CaseIterable {
    case project
    case status
    case statusCategory
    case priority
    case deadline
    case plannedDate
    case created
    case completed
    /// Why an open Task is in the Today list, a `TodayGroup`; not set for other Tasks. It follows from the Deadline,
    /// the Planned date and the Status category, and moves with the day.
    case today
    /// The title, the description and the Task keys.
    case text
}

extension TaskProperty {
    /// What views need to know about the property.
    var definition: TaskPropertyDefinition {
        switch self {
        case .project:
            TaskPropertyDefinition(name: "Project", nameOfNone: "No Project", values: .options(
                own: { task, context in context.project(of: task).map { [$0.id.uuidString] } ?? [] },
                all: { context in
                    context.projects.map { PropertyOption(id: $0.id.uuidString, name: $0.name, key: $0.key) }
                }))
        case .status:
            TaskPropertyDefinition(name: "Status", values: .options(
                own: { task, context in context.state.status(of: task).map { [$0.id.uuidString] } ?? [] },
                all: { context in
                    context.statuses.map { status in
                        PropertyOption(id: status.id.uuidString, name: status.name, implied: [
                            .statusCategory: [status.category.rawValue],
                            .project: status.projectID.map { [$0.uuidString] } ?? []
                        ])
                    }
                }))
        case .statusCategory:
            TaskPropertyDefinition(name: "Status category", values: .options(
                own: { task, context in context.state.status(of: task).map { [$0.category.rawValue] } ?? [] },
                all: { _ in StatusCategory.allCases.map { PropertyOption(value: $0.rawValue, name: $0.name) } }))
        case .priority:
            TaskPropertyDefinition(name: "Priority", nameOfNone: "No priority", values: .options(
                own: { task, _ in task.priority.map { [$0.rawValue] } ?? [] },
                all: { _ in
                    Priority.allCases.reversed().map { PropertyOption(value: $0.rawValue, name: $0.name) }
                }))
        case .deadline:
            TaskPropertyDefinition(
                name: "Deadline", nameOfNone: "No Deadline", values: .day { task, _ in task.deadline })
        case .plannedDate:
            TaskPropertyDefinition(
                name: "Planned date", nameOfNone: "No Planned date", values: .day { task, _ in task.plannedDate })
        case .created:
            TaskPropertyDefinition(
                name: "Created", isGroupable: false, values: .day { task, context in context.day(of: task.createdAt) })
        case .completed:
            TaskPropertyDefinition(
                name: "Completed", nameOfNone: "Not completed", isGroupable: false,
                values: .day { task, context in task.doneAt.map(context.day(of:)) })
        case .today:
            TaskPropertyDefinition(name: "Today", nameOfNone: "Not in Today", values: .options(
                own: { task, context in
                    context.state.status(of: task)
                        .flatMap { TodayGroup(of: task, in: $0.category, today: context.today) }
                        .map { [$0.rawValue] } ?? []
                },
                all: { _ in TodayGroup.allCases.map { PropertyOption(value: $0.rawValue, name: $0.name) } }))
        case .text:
            TaskPropertyDefinition(name: "Text", isGroupable: false, values: .text { task, phrase in
                task.matches(every: [phrase])
            })
        }
    }
}

/// How views read a property of a Task.
struct TaskPropertyDefinition {
    enum Values {
        /// Some of a known list of values, such as records. `own` gives the ids a Task has, `all` every value in
        /// the order of its group. `isList` when a Task can have several: it is then in the group of each.
        case options(
            isList: Bool = false,
            own: (Task, ViewContext) -> [String],
            all: (ViewContext) -> [PropertyOption])
        case day((Task, ViewContext) -> Day?)
        /// Whether the Task's text contains a phrase.
        case text((Task, String) -> Bool)
    }

    /// The name in messages.
    var name: String
    /// The name of the group of Tasks without a value; nil when every Task has one.
    var nameOfNone: String?
    var isGroupable = true
    var values: Values

    /// The operators that make sense for the property.
    var operators: [FilterOperator] {
        let own: [FilterOperator] = switch values {
        case .options(isList: true, _, _): [.includesAny, .includesAll, .includesNone]
        case .options: [.isOneOf, .isNot]
        case .day: [.isOneOf, .isNot, .before, .after]
        case .text: [.includesAny, .includesAll, .includesNone]
        }
        return nameOfNone == nil ? own : own + [.hasNone]
    }
}

/// One of the values of a property such as Project or priority.
struct PropertyOption {
    /// The value in `TaskGroup.value` and in stored conditions.
    var id: String
    /// The name shown to the user.
    var name: String
    /// What an Agent gives besides the id and the name.
    var key: String
    /// The values a Task with this one has for other properties.
    var implied: [TaskProperty: [String]]

    init(id: String, name: String, key: String? = nil, implied: [TaskProperty: [String]] = [:]) {
        self.id = id
        self.name = name
        self.key = key ?? name
        self.implied = implied
    }

    /// A value of an enum: its raw value is both the id and what an Agent gives.
    init(value: String, name: String) {
        self.init(id: value, name: name, key: value)
    }
}
