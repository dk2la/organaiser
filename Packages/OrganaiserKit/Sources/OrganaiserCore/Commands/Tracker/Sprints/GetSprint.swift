import Foundation

/// One sprint with its numbers day by day.
public struct GetSprint: Query {
    public static let name = "get_sprint"
    public static let summary = """
        See how a sprint goes, or how a past one went: its numbers now, at its start and at the end of each day. \
        scope is everything in it but canceled Tasks, started what is in work, completed what is done; target is how \
        much would be completed by then if the scope were spread evenly over the working days, so completed below \
        target means behind. Days to come have only a target. All numbers are estimate points when isInPoints is true \
        and Tasks otherwise. An upcoming sprint has a capacity instead: what the last three completed sprints (basis) \
        completed on average; a scope above it is probably too much. A past sprint has in outcome how many Tasks were \
        completed, canceled, went on to the next sprint or left for Backlog. To see its Tasks, use list_tasks with a \
        filter on sprint.
        """
    public static let argumentDescriptions = [
        "projectKey": "The Project key (any case), e.g. ORG.",
        "sprint": "current (the default), next or previous, or a sprint from list_sprints: its number, name or id."
    ]

    public var projectKey: String
    public var sprint: String?

    public init(projectKey: String, sprint: String? = nil) {
        self.projectKey = projectKey
        self.sprint = sprint
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> SprintReport {
        let state = context.state
        let project = try state.requireProject(withKey: projectKey)
        let index = context.sprints()
        guard let timeline = index.timelines[project.id] else {
            throw .validation(field: "sprint", message: """
                Project \(project.key) does not use sprints. set_up_sprints switches them on.
                """)
        }
        let entry = try timeline.entry(for: sprint ?? RelativeSprint.current.rawValue, in: project)
        let members = state.tasks.values.filter {
            $0.projectID == project.id && !$0.isInTrash && index.entry(of: $0)?.sprint.id == entry.sprint.id
        }
        let numbers = state.numbers(of: entry.sprint, with: members)
        let isInPoints = numbers?.isInPoints
            ?? state.sprintResults[entry.sprint.id]?.isInPoints ?? (project.estimateSettings != nil)
        var report = SprintReport(sprint: entry.sprint, isInPoints: isInPoints, numbers: numbers, days: [])
        if entry.sprint.phase == .upcoming {
            report.capacity = state.capacity(for: project, in: timeline)
        } else {
            let history = SprintHistory(
                of: entry, in: state, index: index, isInPoints: isInPoints, now: numbers, at: context.now)
            (report.start, report.days) = (history.start, history.days())
        }
        if entry.sprint.phase == .past {
            report.outcome = SprintOutcomes(state.sprintResults[entry.sprint.id])
        }
        return report
    }
}

extension TrackerState {
    /// What the last three completed sprints completed on average. One without Tasks says nothing about how much fits,
    /// and neither does one that was counted differently, in Tasks before the Project used estimates: earlier ones take
    /// their place. nil when there is none.
    func capacity(for project: Project, in timeline: SprintTimeline) -> SprintCapacity? {
        let isInPoints = project.estimateSettings != nil
        let basis = timeline.entries.reversed().lazy
            .filter { $0.sprint.phase == .past }
            .compactMap { entry in self.numbers(of: entry.sprint, with: []).map { (entry.sprint.number, $0) } }
            .filter { $0.1.isInPoints == isInPoints }
            .prefix(3).map { CompletedSprint(number: $0.0, completed: $0.1.completed) }
        guard !basis.isEmpty else { return nil }
        let average = Double(basis.reduce(0) { $0 + $1.completed }) / Double(basis.count)
        return SprintCapacity(amount: Int(average.rounded()), isInPoints: isInPoints, basis: Array(basis))
    }
}
