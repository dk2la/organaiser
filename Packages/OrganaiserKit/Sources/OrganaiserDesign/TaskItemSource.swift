import OrganaiserCore

/// Makes what the rows and cards of a view show: the properties the user wants to see, as far as a Task has them.
/// It looks names up once for all rows, so make one per result and not one per row.
public struct TaskItemSource {
    private let result: ViewResult
    private let days: RelativeDays
    private let shown: Set<VisibleProperty>
    private let showsStatusOnCard: Bool
    private let showsPriorityOnCard: Bool
    private let statuses: [Status.ID: (mark: StatusMark, isClosed: Bool)]
    private let projects: [Project.ID: String]
    private let labels: [TaskLabel.ID: (order: Int, label: TaskLabel)]
    private let epics: [Epic.ID: String]
    private let milestones: [Milestone.ID: String]
    private let sprints: [Sprint.ID: Sprint]
    private let parents: [OrganaiserCore.Task.ID: String]

    /// - Parameter view: the view the rows are in. In that of a sprint they do not name the sprint.
    public init(
        _ result: ViewResult, of view: TrackerViewID, settings: ViewSettings, projects: [Project], on days: RelativeDays
    ) {
        self.result = result
        self.days = days
        // What the header of a Task's group or the title of the view says about it needs no saying again.
        var told = Set([result.groups.first?.property, result.subgroupTotals?.first?.property].compactMap(\.self))
        if case .sprint = view { told.insert(.sprint) }
        shown = Set(VisibleProperty.allCases.filter { visible in
            guard settings.shows(visible) else { return false }
            guard let property = visible.property, told.contains(property) else { return true }
            return ![.project, .epic, .milestone, .sprint, .agent, .parent].contains(property)
        })
        showsStatusOnCard = told.isDisjoint(with: [.status, .statusCategory])
        showsPriorityOnCard = !told.contains(.priority)
        let sets = Dictionary(grouping: result.statuses, by: \.projectID)
        statuses = Dictionary(uniqueKeysWithValues: result.statuses.map {
            ($0.id, (StatusMark($0, in: sets[$0.projectID] ?? []), $0.category.isClosed))
        })
        self.projects = Dictionary(uniqueKeysWithValues: projects.map { ($0.id, $0.name) })
        labels = Dictionary(uniqueKeysWithValues: result.labels.enumerated().map { ($1.id, ($0, $1)) })
        epics = Dictionary(uniqueKeysWithValues: result.epics.map { ($0.id, $0.name) })
        milestones = Dictionary(uniqueKeysWithValues: result.milestones.map { ($0.id, $0.name) })
        sprints = Dictionary(uniqueKeysWithValues: (result.sprints ?? []).map { ($0.id, $0) })
        parents = Dictionary(uniqueKeysWithValues: result.parents.map { ($0.id, $0.title) })
    }

    public func content(of task: OrganaiserCore.Task) -> TaskItemContent {
        let status = statuses[task.statusID]
        let isClosed = status?.isClosed ?? false
        var content = TaskItemContent(
            key: task.key.description, title: task.title,
            priority: shows(.priority) ? task.priority.map { PriorityGlyph($0) } : nil,
            status: shows(.status) ? status?.mark : nil)
        content.showsKey = shown.contains(.taskKey)
        content.showsStatusOnCard = showsStatusOnCard
        content.showsPriorityOnCard = showsPriorityOnCard
        addNames(of: task, to: &content)
        if shown.contains(.subtasks) { content.add(.subtasks(result.progress(of: task))) }
        if shows(.estimate), let name = result.estimate(of: task)?.name {
            content.add(.named(name, .estimate, icon: TaskPropertyIcon(.property(.estimate)), spoken: "estimate"))
        }
        if shows(.relation), !isClosed, result.isBlocked(task) { content.add(.blocked) }
        addDays(of: task, isClosed: isClosed, to: &content)
        return content
    }

    private func addNames(of task: OrganaiserCore.Task, to content: inout TaskItemContent) {
        if shows(.label), let ids = task.labelIDs, !ids.isEmpty {
            let own = ids.compactMap { labels[$0] }.sorted { $0.order < $1.order }.map(\.label)
            TaskValue.labels(own).forEach { content.add($0) }
        }
        add(task.parentID.flatMap { parents[$0] }, .parent, as: .parent, spoken: "subtask of", to: &content)
        add(task.projectID.flatMap { projects[$0] }, .project, as: .project, spoken: "project", to: &content)
        add(task.epicID.flatMap { epics[$0] }, .epic, as: .epic, spoken: "epic", to: &content)
        add(task.milestoneID.flatMap { milestones[$0] }, .milestone, as: .milestone, spoken: "milestone", to: &content)
        if shows(.sprint), let sprint = task.sprintID.flatMap({ sprints[$0] }) {
            content.add(.named(sprint.name, .sprint, icon: .symbol(sprint.phase.systemImage), spoken: "sprint"))
        }
        add(task.agent, .agent, as: .agent, spoken: "for", to: &content)
    }

    private func add(
        _ name: String?, _ property: TaskProperty, as kind: TaskValue.Kind, spoken: String,
        to content: inout TaskItemContent
    ) {
        guard let name, shows(property) else { return }
        content.add(.named(name, kind, icon: TaskPropertyIcon(.property(property)), spoken: spoken))
    }

    private func addDays(of task: OrganaiserCore.Task, isClosed: Bool, to content: inout TaskItemContent) {
        if shows(.created) {
            let day = Day(containing: task.createdAt, in: days.timeZone)
            content.add(.day(day, .created, of: .created, on: days))
        }
        if shows(.completed) {
            let day = task.doneAt.map { Day(containing: $0, in: days.timeZone) }
            content.add(.day(day, .completed, of: .completed, on: days))
        }
        if shows(.plannedDate) { content.add(.planned(task.plannedDate, isClosed: isClosed, on: days)) }
        if shows(.deadline) { content.add(.deadline(task.deadline, isClosed: isClosed, on: days)) }
    }

    private func shows(_ property: TaskProperty) -> Bool {
        VisibleProperty(property).map(shown.contains) ?? false
    }
}
