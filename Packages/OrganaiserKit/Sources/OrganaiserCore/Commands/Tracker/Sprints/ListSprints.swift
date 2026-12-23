/// The sprints of a Project with what they add up to.
public struct ListSprints: Query {
    public static let name = "list_sprints"
    public static let summary = """
        List the sprints of a Project by number: past, current and upcoming ones, with their first and last day and \
        what they add up to: scope is all Tasks but the canceled, started those in work, completed those done; no \
        numbers means no Tasks. With isInPoints they are estimate points. A past sprint has the numbers of its end, \
        before its open Tasks went on to the next. Without settings the Project never used sprints; while isOn is \
        false it has past ones only. To see the Tasks, use list_tasks with a filter on sprint, e.g. current or next; \
        to plan, set sprint with update_tasks.
        """
    public static let argumentDescriptions = ["projectKey": "The Project key (any case), e.g. ORG."]

    public var projectKey: String

    public init(projectKey: String) {
        self.projectKey = projectKey
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> ProjectSprints {
        context.sprints(of: try context.state.requireProject(withKey: projectKey))
    }
}

/// How a Project plans in sprints, and its sprints.
public struct ProjectSprints: Hashable, Codable, Sendable {
    public var projectID: Project.ID
    /// nil when the Project has never used sprints.
    public var settings: SprintSettings?
    /// By number. While sprints are off only past ones.
    public var sprints: [SprintDetails]
}

public struct SprintDetails: Hashable, Codable, Sendable, Identifiable {
    public var sprint: Sprint
    /// What it adds up to, for a past one at its end; nil when it has no Tasks that count.
    public var numbers: SprintNumbers?

    public var id: Sprint.ID { sprint.id }
}

extension CommandContext {
    func sprints(of project: Project) -> ProjectSprints {
        var state = state
        // The command may have just ended a sprint.
        _ = state.rollOverSprints(at: now)
        let index = SprintIndex(state, now: now)
        let own = state.tasks.values.filter { $0.projectID == project.id && $0.sprintID != nil && !$0.isInTrash }
        let members = Dictionary(grouping: own) { index.entry(of: $0)?.sprint.id }
        let shown = index.timelines[project.id]?.shown(with: Set(members.keys.compactMap(\.self))) ?? []
        return ProjectSprints(
            projectID: project.id, settings: state.sprintPlan(of: project.id)?.settings,
            sprints: shown.map {
                SprintDetails(sprint: $0, numbers: state.numbers(of: $0, with: members[$0.id] ?? []))
            })
    }
}
