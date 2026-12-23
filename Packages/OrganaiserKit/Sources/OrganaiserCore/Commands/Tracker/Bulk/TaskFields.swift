import Foundation

/// The fields the bulk commands and the single-property commands set on a Task; nil leaves a field alone.
/// This is the one place with the rules of each field.
///
/// A new Task property needs: a property here with its description, a line in `applyProperties`, and a
/// `ClearableTaskField` when a Task can be without it.
public struct TaskFields: Hashable, Codable, Sendable, ArgumentsDescribing {
    public static let argumentDescriptions = [
        "projectKey": """
            The Project key of the Task's Project (any case). Moving a Task to another Project gives it a new Task \
            key, and the Status with the same name and category there (otherwise the first one of the category) \
            unless a Status is given too. Its subtasks from the same Project move along, at every depth.
            """,
        "status": """
            The Status: its name (any case) or its id, looked up in the set of the Task's Project; when projectKey \
            is given too, in the set of that Project. list_statuses lists them.
            """,
        "category": """
            Instead of status: the first Status of this category in the set of the Task's Project. \
            A Task that already is in the category stays where it is.
            """,
        "description": "Free-form context for the Task; an empty string removes it.",
        "priority": "How much the Task matters.",
        "deadline": "The day by which the Task must be done, as YYYY-MM-DD.",
        "plannedDate": "The day the user intends to work on the Task, as YYYY-MM-DD.",
        "labels": """
            All labels of the Task, by name (any case) or id: they replace those it has; an empty list removes them \
            all. A name means the label of the Task's Project, otherwise the shared one; when projectKey is given \
            too, of that Project. list_labels lists them; a label that does not exist is an error.
            """,
        "addLabels": "Instead of labels: labels to add to those the Task has.",
        "removeLabels": """
            Instead of labels: labels to take off the Task. One it does not have is ignored, so the same change fits \
            Tasks with different labels.
            """,
        "agent": """
            The name of the Agent the Task is for, e.g. yours as you gave it when connecting; an empty string \
            removes it.
            """,
        "parent": """
            The Task key or id of the Task this one is a subtask of. A new subtask takes the Project and the priority \
            of its parent unless they are given; an existing Task keeps its own. Subtasks can have subtasks, but a \
            Task cannot be below itself.
            """
    ]

    /// The Project key of the Task's Project (any case).
    public var projectKey: String?
    /// The name (any case) or the id of a Status in the set of the Task's (new) Project.
    public var status: String?
    /// Instead of `status`: the first Status of this category in that set.
    public var category: StatusCategory?
    public var description: String?
    public var priority: Priority?
    public var deadline: Day?
    public var plannedDate: Day?
    /// Names or ids of all labels the Task gets instead of those it has.
    public var labels: [String]?
    /// Instead of `labels`: names or ids of labels to add to or to take off the Task.
    public var addLabels: [String]?
    public var removeLabels: [String]?
    /// The name of the Agent the Task is for; an empty one removes it.
    public var agent: String?
    /// The Task key or id of the Task this one is a subtask of.
    public var parent: String?

    public init(
        projectKey: String? = nil, status: String? = nil, category: StatusCategory? = nil,
        description: String? = nil, priority: Priority? = nil, deadline: Day? = nil, plannedDate: Day? = nil,
        labels: [String]? = nil, addLabels: [String]? = nil, removeLabels: [String]? = nil, agent: String? = nil,
        parent: String? = nil
    ) {
        self.projectKey = projectKey
        self.status = status
        self.category = category
        self.description = description
        self.priority = priority
        self.deadline = deadline
        self.plannedDate = plannedDate
        self.labels = labels
        self.addLabels = addLabels
        self.removeLabels = removeLabels
        self.agent = agent
        self.parent = parent
    }
}

/// A field of a Task that can be cleared, named like the argument that sets it.
public enum ClearableTaskField: String, Hashable, Codable, Sendable, CaseIterable, ArgumentSchemaProviding {
    /// Takes the Task out of its Project.
    case projectKey
    case description
    case priority
    case deadline
    case plannedDate
    case labels
    case agent
    /// Makes the Task no subtask any more.
    case parent
}

extension TaskFields {
    /// Everything but the Project and the Status, which decide a Task's key and set (see `CommandContext`).
    /// `task` is in its new Project already. `state` is there to look up what a property refers to.
    func applyProperties(
        to task: inout Task, clearing: Set<ClearableTaskField> = [], in state: TrackerState
    ) throws(CommandError) {
        let text = description?.trimmingCharacters(in: .whitespacesAndNewlines)
        task.description = try clearing.value(of: .description, given: text, current: task.description)
        if text == "" { task.description = nil }
        task.priority = try clearing.value(of: .priority, given: priority, current: task.priority)
        task.deadline = try clearing.value(
            of: .deadline, given: Self.valid(deadline, "deadline"), current: task.deadline)
        task.plannedDate = try clearing.value(
            of: .plannedDate, given: Self.valid(plannedDate, "plannedDate"), current: task.plannedDate)
        try applyLabels(to: &task, clearing: clearing, in: state)
        task.agent = try clearing.value(of: .agent, given: agent, current: task.agent)
            .flatMap(TrackerState.validAgentName)
        task.parentID = try parentID(for: task, clearing: clearing, in: state)
    }

    /// Whether the fields ask for a Status.
    var changesStatus: Bool { status != nil || category != nil }

    /// The Status the fields ask for; nil when they leave it alone.
    func statusChoice() throws(CommandError) -> StatusChoice? {
        guard let status else { return category.map(StatusChoice.category) }
        guard category == nil else {
            throw .validation(field: "status", message: "Give either a status or a category, not both.")
        }
        return .nameOrID(status)
    }

    private static func valid(_ day: Day?, _ field: String) throws(CommandError) -> Day? {
        if let day, !day.isValid { throw .validation(field: field, message: "\(day) is not a valid day.") }
        return day
    }
}

extension Set<ClearableTaskField> {
    /// The value `field` gets: none when it is cleared, else the given one, else the current one.
    func value<Value>(
        of field: ClearableTaskField, given: Value?, current: Value?
    ) throws(CommandError) -> Value? {
        guard contains(field) else { return given ?? current }
        guard given == nil else {
            throw .validation(
                field: field.rawValue, message: "Give a \(field.rawValue) or clear it, not both.")
        }
        return nil
    }
}
