/// Changes the fields of an epic. Arguments left out stay as they are.
public struct EditEpic: Command {
    public static let name = "edit_epic"
    public static let summary = """
        Change an epic: its name, description, priority, state, start and target day. Leave an argument out to keep \
        it; list the fields to remove in clear. An epic without a start day gets today when it goes In Progress. \
        Its state does not follow from its Tasks, and its Tasks do not change with it.
        """
    public static let argumentDescriptions = [
        "epic": EpicArguments.epic,
        "projectKey": EpicArguments.projectKey,
        "name": "The new name.",
        "description": "The new description, in Markdown; an empty string removes it.",
        "priority": "How much the epic matters.",
        "state": "How far the epic is.",
        "startDay": "The day the work starts, as YYYY-MM-DD.",
        "targetDay": "The day the epic should be completed by, as YYYY-MM-DD.",
        "clear": "The fields to remove."
    ]

    /// A field an epic can be without.
    public enum Field: String, Hashable, Codable, Sendable, CaseIterable, ArgumentSchemaProviding {
        case description
        case priority
        case startDay
        case targetDay
    }

    public var epic: String
    public var projectKey: String?
    public var name: String?
    public var description: String?
    public var priority: Priority?
    public var state: EpicState?
    public var startDay: Day?
    public var targetDay: Day?
    public var clear: [Field]?

    public init(
        epic: String, projectKey: String? = nil, name: String? = nil, description: String? = nil,
        priority: Priority? = nil, state: EpicState? = nil, startDay: Day? = nil, targetDay: Day? = nil,
        clear: [Field]? = nil
    ) {
        self.epic = epic
        self.projectKey = projectKey
        self.name = name
        self.description = description
        self.priority = priority
        self.state = state
        self.startDay = startDay
        self.targetDay = targetDay
        self.clear = clear
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Epic {
        var epic = try context.state.epic(epic, projectKey: projectKey)
        let clear = Set(clear ?? [])
        if let name { epic.name = try context.state.validEpicName(name, in: epic.projectID, excluding: epic.id) }
        epic.description = try clear.value(of: .description, given: description, current: epic.description)?.nonEmpty
        epic.priority = try clear.value(of: .priority, given: priority, current: epic.priority)
        epic.startDay = try clear.value(
            of: .startDay, given: TaskFields.valid(startDay, "startDay"), current: epic.startDay)
        epic.targetDay = try clear.value(
            of: .targetDay, given: TaskFields.valid(targetDay, "targetDay"), current: epic.targetDay)
        if let state { epic.enter(state, today: context.today) }
        context.state.epics[epic.id] = epic
        return epic
    }
}

/// Puts an epic at another place among those of its Project.
public struct MoveEpic: Command {
    public static let name = "move_epic"
    public static let summary = """
        Move an epic to another place among the epics of its Project. Returns them in their new order.
        """
    public static let argumentDescriptions = [
        "epic": EpicArguments.epic,
        "projectKey": EpicArguments.projectKey,
        "position": EpicArguments.position
    ]

    public var epic: String
    public var projectKey: String?
    public var position: Int

    public init(epic: String, projectKey: String? = nil, position: Int) {
        self.epic = epic
        self.projectKey = projectKey
        self.position = position
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> [Epic] {
        var epic = try context.state.epic(epic, projectKey: projectKey)
        let all = context.state.epics(of: epic.projectID)
        let others = all.filter { $0.id != epic.id }
        let position = try TrackerState.validPosition(position, among: others.count)
        guard all[position].id != epic.id else { return all }
        epic.manualOrder = OrderText.place(epic.id, at: position, among: others, now: context.now)
        context.state.epics[epic.id] = epic
        return context.state.epics(of: epic.projectID)
    }
}

/// Deletes an epic with its milestones. Its Tasks do not change (see `TrackerState+Epics`), so undoing it puts them
/// back in it whatever happened to them since.
public struct DeleteEpic: Command {
    public static let name = "delete_epic"
    public static let summary = """
        Delete an epic with its milestones. Its Tasks stay, without an epic. The deletion can be undone from the \
        Activity log, which also puts the Tasks back in it. To keep a record of an epic that is over, set its state \
        to completed or canceled instead.
        """
    public static let argumentDescriptions = [
        "epic": EpicArguments.epic,
        "projectKey": EpicArguments.projectKey
    ]

    public var epic: String
    public var projectKey: String?

    public init(epic: String, projectKey: String? = nil) {
        self.epic = epic
        self.projectKey = projectKey
    }

    public func execute(in context: inout CommandContext) throws(CommandError) {
        let epic = try context.state.epic(epic, projectKey: projectKey)
        context.state.epics[epic.id] = nil
        context.state.milestones = context.state.milestones.filter { $0.value.epicID != epic.id }
    }
}
