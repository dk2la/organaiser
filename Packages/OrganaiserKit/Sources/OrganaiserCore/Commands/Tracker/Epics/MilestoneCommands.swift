/// Adds a milestone to an epic.
public struct CreateMilestone: Command {
    public static let name = "create_milestone"
    public static let summary = """
        Add a milestone, a stage of the work, to an epic, after those it has. create_epic can make a new epic with \
        its milestones in one step.
        """
    public static let argumentDescriptions = [
        "epic": EpicArguments.epic,
        "projectKey": EpicArguments.projectKey,
        "name": "The milestone's name, unique in the epic (any case).",
        "description": "What the milestone is about, in Markdown.",
        "day": "The day the milestone should be reached, as YYYY-MM-DD."
    ]

    public var epic: String
    public var projectKey: String?
    public var name: String
    public var description: String?
    public var day: Day?

    public init(epic: String, projectKey: String? = nil, name: String, description: String? = nil, day: Day? = nil) {
        self.epic = epic
        self.projectKey = projectKey
        self.name = name
        self.description = description
        self.day = day
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Milestone {
        let epic = try context.state.epic(epic, projectKey: projectKey)
        return try context.addMilestone(NewMilestone(name: name, description: description, day: day), to: epic)
    }
}

/// Changes the fields of a milestone. Arguments left out stay as they are.
public struct EditMilestone: Command {
    public static let name = "edit_milestone"
    public static let summary = """
        Change the name, the description or the day of a milestone. Leave an argument out to keep it; list the fields \
        to remove in clear.
        """
    public static let argumentDescriptions = [
        "milestone": EpicArguments.milestone,
        "epic": EpicArguments.epicOfMilestone,
        "projectKey": EpicArguments.projectKey,
        "name": "The new name.",
        "description": "The new description, in Markdown; an empty string removes it.",
        "day": "The day the milestone should be reached, as YYYY-MM-DD.",
        "clear": "The fields to remove."
    ]

    /// A field a milestone can be without.
    public enum Field: String, Hashable, Codable, Sendable, CaseIterable, ArgumentSchemaProviding {
        case description
        case day
    }

    public var milestone: String
    public var epic: String?
    public var projectKey: String?
    public var name: String?
    public var description: String?
    public var day: Day?
    public var clear: [Field]?

    public init(
        milestone: String, epic: String? = nil, projectKey: String? = nil, name: String? = nil,
        description: String? = nil, day: Day? = nil, clear: [Field]? = nil
    ) {
        self.milestone = milestone
        self.epic = epic
        self.projectKey = projectKey
        self.name = name
        self.description = description
        self.day = day
        self.clear = clear
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Milestone {
        var milestone = try context.state.milestone(milestone, epic: epic, projectKey: projectKey)
        let clear = Set(clear ?? [])
        if let name, let owner = context.state.epics[milestone.epicID] {
            milestone.name = try context.state.validMilestoneName(name, in: owner, excluding: milestone.id)
        }
        milestone.description = try clear.value(
            of: .description, given: description, current: milestone.description)?.nonEmpty
        milestone.day = try clear.value(of: .day, given: TaskFields.valid(day, "day"), current: milestone.day)
        context.state.milestones[milestone.id] = milestone
        return milestone
    }
}

/// Puts a milestone at another place in its epic, or with its Tasks into another epic of the Project.
public struct MoveMilestone: Command {
    public static let name = "move_milestone"
    public static let summary = """
        Move a milestone to another place among the milestones of its epic, or into another epic of the same Project; \
        then its Tasks move to that epic too. Returns the milestones of the epic it is in now, in order.
        """
    public static let argumentDescriptions = [
        "milestone": EpicArguments.milestone,
        "epic": EpicArguments.epicOfMilestone,
        "projectKey": EpicArguments.projectKey,
        "toEpic": "The name or id of the epic to move it into; omit to keep it in its epic.",
        "position": "The 0-based place it takes among the others there (0 is first); omit for the end."
    ]

    public var milestone: String
    public var epic: String?
    public var projectKey: String?
    public var toEpic: String?
    /// nil for the end.
    public var position: Int?

    public init(
        milestone: String, epic: String? = nil, projectKey: String? = nil, toEpic: String? = nil, position: Int? = nil
    ) {
        self.milestone = milestone
        self.epic = epic
        self.projectKey = projectKey
        self.toEpic = toEpic
        self.position = position
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> [Milestone] {
        var milestone = try context.state.milestone(milestone, epic: epic, projectKey: projectKey)
        let target = try toEpic.map { reference throws(CommandError) in
            try context.state.epic(reference, toMove: milestone)
        }
        let all = context.state.milestones(of: target?.id ?? milestone.epicID)
        let others = all.filter { $0.id != milestone.id }
        let position = try TrackerState.validPosition(position ?? others.count, among: others.count)
        guard others.count == all.count || all[position].id != milestone.id else { return all }

        if let target, target.id != milestone.epicID {
            milestone.name = try context.state.validMilestoneName(milestone.name, in: target)
            // Also those in Trash: they can come back.
            for task in context.state.tasks.values where context.state.milestone(of: task)?.id == milestone.id {
                context.state.tasks[task.id]?.epicID = target.id
            }
            milestone.epicID = target.id
        }
        milestone.manualOrder = OrderText.place(milestone.id, at: position, among: others, now: context.now)
        context.state.milestones[milestone.id] = milestone
        return context.state.milestones(of: milestone.epicID)
    }
}

private extension TrackerState {
    /// The epic to move `milestone` into: one of the same Project.
    func epic(_ reference: String, toMove milestone: Milestone) throws(CommandError) -> Epic {
        guard let projectID = epics[milestone.epicID]?.projectID else { throw .notFound("The milestone’s epic") }
        return try epic(reference, forTasksIn: projectID, field: "toEpic")
    }
}

/// Deletes a milestone. Its Tasks do not change (see `TrackerState+Epics`), so undoing it gives it back to them.
public struct DeleteMilestone: Command {
    public static let name = "delete_milestone"
    public static let summary = """
        Delete a milestone. Its Tasks stay in the epic, without a milestone. The deletion can be undone from the \
        Activity log, which also gives the milestone back to its Tasks.
        """
    public static let argumentDescriptions = [
        "milestone": EpicArguments.milestone,
        "epic": EpicArguments.epicOfMilestone,
        "projectKey": EpicArguments.projectKey
    ]

    public var milestone: String
    public var epic: String?
    public var projectKey: String?

    public init(milestone: String, epic: String? = nil, projectKey: String? = nil) {
        self.milestone = milestone
        self.epic = epic
        self.projectKey = projectKey
    }

    public func execute(in context: inout CommandContext) throws(CommandError) {
        let milestone = try context.state.milestone(milestone, epic: epic, projectKey: projectKey)
        context.state.milestones[milestone.id] = nil
    }
}
