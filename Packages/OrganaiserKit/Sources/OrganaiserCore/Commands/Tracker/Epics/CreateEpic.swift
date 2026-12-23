/// Adds an epic to a Project, with its milestones.
public struct CreateEpic: Command {
    public static let name = "create_epic"
    public static let summary = """
        Create an epic, a larger piece of work in one Project, together with its milestones (its stages) in order. \
        It goes to the end of the Project's epics. Its name is unique in the Project (any case). \
        Put Tasks in it with create_tasks or update_tasks.
        """
    public static let argumentDescriptions = [
        "name": "The epic's name.",
        "projectKey": "The Project key (any case) of the Project the epic is in; it stays there.",
        "description": "What the epic is about, in Markdown.",
        "priority": "How much the epic matters; omit for no priority.",
        "state": """
            How far the epic is: backlog (default), planned, inProgress, completed or canceled. In progress it gets \
            today as its start day unless one is given.
            """,
        "startDay": "The day the work starts, as YYYY-MM-DD.",
        "targetDay": "The day the epic should be completed by, as YYYY-MM-DD.",
        "milestones": "The epic's milestones in order; omit for none."
    ]

    public var name: String
    public var projectKey: String
    public var description: String?
    public var priority: Priority?
    /// nil for Backlog.
    public var state: EpicState?
    public var startDay: Day?
    public var targetDay: Day?
    public var milestones: [NewMilestone]?

    public init(
        name: String, projectKey: String, description: String? = nil, priority: Priority? = nil,
        state: EpicState? = nil, startDay: Day? = nil, targetDay: Day? = nil, milestones: [NewMilestone]? = nil
    ) {
        self.name = name
        self.projectKey = projectKey
        self.description = description
        self.priority = priority
        self.state = state
        self.startDay = startDay
        self.targetDay = targetDay
        self.milestones = milestones
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> EpicDetails {
        let project = try context.state.requireProject(withKey: projectKey)
        let id = context.newID()
        let others = context.state.epics(of: project.id)
        var epic = Epic(
            id: id, name: try context.state.validEpicName(name, in: project.id), projectID: project.id,
            description: description?.nonEmpty, priority: priority,
            startDay: try TaskFields.valid(startDay, "startDay"),
            targetDay: try TaskFields.valid(targetDay, "targetDay"),
            manualOrder: OrderText.place(id, at: others.count, among: others, now: context.now),
            createdAt: context.now)
        if let state { epic.enter(state, today: context.today) }
        context.state.epics[id] = epic
        for (index, milestone) in (milestones ?? []).enumerated() {
            do throws(CommandError) {
                _ = try context.addMilestone(milestone, to: epic)
            } catch {
                throw .item(path: "milestones[\(index)]", name: milestone.name.trimmed, error: error)
            }
        }
        return context.state.details(of: [epic])[0]
    }
}

/// One milestone of `CreateEpic`.
public struct NewMilestone: Hashable, Codable, Sendable, ArgumentsDescribing {
    public static let argumentDescriptions = [
        "name": "The milestone's name, unique in the epic (any case).",
        "description": "What the milestone is about, in Markdown.",
        "day": "The day the milestone should be reached, as YYYY-MM-DD."
    ]

    public var name: String
    public var description: String?
    public var day: Day?

    public init(name: String, description: String? = nil, day: Day? = nil) {
        self.name = name
        self.description = description
        self.day = day
    }
}
