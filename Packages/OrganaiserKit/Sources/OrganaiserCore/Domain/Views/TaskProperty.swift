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
    case label
    case epic
    case milestone
    case sprint
    case estimate
    case deadline
    case plannedDate
    case agent
    /// What Relations make of a Task, `RelationRole`s.
    case relation
    /// The states of its pull requests, `GitHubLink.State`s.
    case link
    /// The Task it is a subtask of.
    case parent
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
            TaskPropertyDefinition(name: "Project", nameOfNone: "No Project", visibility: .hidden, values: .options(
                own: { task, context in context.project(of: task).map { [$0.id.uuidString] } ?? [] },
                all: { context in
                    context.projects.map { project in
                        PropertyOption(
                            id: project.id.uuidString, name: project.name, key: project.key,
                            detail: project.isInTrash ? "In Trash" : nil)
                    }
                }))
        case .status:
            TaskPropertyDefinition(name: "Status", values: .options(
                own: { task, context in context.state.status(of: task).map { [$0.id.uuidString] } ?? [] },
                all: { context in
                    context.statuses.map { status in
                        var option = PropertyOption(
                            id: status.id.uuidString, name: status.name,
                            detail: context.sets.count > 1 ? context.nameOfSet(status.projectID) : nil,
                            icon: .status(status.category),
                            implied: [
                                .statusCategory: [status.category.rawValue],
                                .project: status.projectID.map { [$0.uuidString] } ?? []
                            ])
                        option.isShownEmpty = !status.isDuplicate
                        return option
                    }
                }))
        case .statusCategory:
            TaskPropertyDefinition(name: "Status category", visibility: .never, values: .options(
                own: { task, context in context.state.status(of: task).map { [$0.category.rawValue] } ?? [] },
                all: { _ in
                    StatusCategory.allCases.map {
                        PropertyOption(value: $0.rawValue, name: $0.name, icon: .status($0))
                    }
                }))
        case .priority:
            TaskPropertyDefinition(name: "Priority", nameOfNone: "No priority", values: .options(
                own: { task, _ in task.priority.map { [$0.rawValue] } ?? [] },
                all: { _ in
                    Priority.allCases.reversed().map {
                        PropertyOption(value: $0.rawValue, name: $0.name, icon: .priority($0))
                    }
                }))
        case .label: .label
        case .epic: .epic
        case .milestone: .milestone
        case .sprint: .sprint
        case .estimate: .estimate
        case .deadline:
            TaskPropertyDefinition(
                name: "Deadline", nameOfNone: "No Deadline", values: .day { task, _ in task.deadline })
        case .plannedDate:
            TaskPropertyDefinition(
                name: "Planned date", nameOfNone: "No Planned date", values: .day { task, _ in task.plannedDate })
        case .agent:
            TaskPropertyDefinition(name: "Agent", nameOfNone: "No Agent", takesAnyValue: true, values: .options(
                own: { task, _ in task.agent.map { [$0] } ?? [] },
                all: { context in context.state.agentNames.map { PropertyOption(id: $0, name: $0) } }))
        case .relation: .relation
        case .link: .link
        case .parent: .parent
        case .created:
            TaskPropertyDefinition(
                name: "Created", isGroupable: false, visibility: .hidden,
                values: .day { task, context in context.day(of: task.createdAt) })
        case .completed:
            TaskPropertyDefinition(
                name: "Completed", nameOfNone: "Not completed", isGroupable: false, visibility: .hidden,
                values: .day { task, context in task.doneAt.map(context.day(of:)) })
        case .today:
            TaskPropertyDefinition(name: "Today", nameOfNone: "Not in Today", visibility: .never, values: .options(
                own: { task, context in
                    context.state.status(of: task)
                        .flatMap { TodayGroup(of: task, in: $0.category, today: context.today) }
                        .map { [$0.rawValue] } ?? []
                },
                all: { _ in TodayGroup.allCases.map { PropertyOption(value: $0.rawValue, name: $0.name) } }))
        case .text:
            TaskPropertyDefinition(name: "Text", isGroupable: false, visibility: .never, values: .text { task, phrase in
                task.matches(every: [phrase])
            })
        }
    }
}

/// How views read a property of a Task.
struct TaskPropertyDefinition {
    /// Whether rows and cards show the property when the user has not chosen.
    enum Visibility {
        case shown, hidden
        /// There is nothing to show, so it cannot be switched on either.
        case never
    }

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

    struct LookUp {
        /// What to give, for a value that is not found.
        var hint: String
        /// The id of the value, or nil.
        var find: (String, ViewContext) -> String?
    }

    /// The name in messages.
    var name: String
    /// The name of the group of Tasks without a value; nil when every Task has one.
    var nameOfNone: String?
    var isGroupable = true
    var visibility = Visibility.shown
    /// Whether a value need not be one of the options: names that anyone can type. One that no Task has finds
    /// nothing, instead of being a mistake.
    var takesAnyValue = false
    /// Whether Tasks of the view can have the property at all, for one that Projects switch on; nil when they always
    /// can. Where they cannot, no menu mentions it.
    var isUsed: ((ViewContext) -> Bool)?
    /// Finds a value that is not one of the options, because these are only the ones worth offering.
    var lookUp: LookUp?
    /// Whether a value found that way is its own name, not a record that is missing.
    var isOwnName = false
    /// Values that stand for others at the moment, such as the current sprint; nil when there are none.
    var relative: ((ViewContext) -> [PropertyOption])?
    /// The ids of the Projects that Tasks with one of the values (given by id) are from, "" for no Project; nil when
    /// they can be from any. Only for a property whose values belong to a Project.
    var projects: ((Set<String>, ViewContext) -> Set<String>?)?
    var values: Values

    /// The operators that make sense for the property.
    var operators: [FilterOperator] {
        let own: [FilterOperator] = switch values {
        case .options(isList: true, _, _): [.includesAny, .includesAll, .includesNone]
        case .options: [.isOneOf, .isNot]
        case .day: [.isOneOf, .isNot, .before, .after]
        case .text: [.includesAny, .includesAll, .includesNone]
        }
        return nameOfNone == nil ? own : own + [.hasNone, .hasAny]
    }
}
