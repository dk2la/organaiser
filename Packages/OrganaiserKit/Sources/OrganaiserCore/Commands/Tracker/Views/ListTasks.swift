/// The Tasks of a view: filtered, grouped and ordered. The one query behind the list, the board, Saved views and
/// the Agent. Search and the morning notification do not use it, so a filter never hides anything from them.
public struct ListTasks: Query {
    public static let name = "list_tasks"
    public static let summary = """
        List Tasks (not those in Trash), filtered, grouped and ordered as you ask, with a count per group. \
        Without arguments it lists every open Task and those closed in the last week, in one group. \
        For the Today list, group by today, order by priority, and filter on today is overdue, dueToday, planned or \
        started. \
        For a board, group by status with showsEmptyGroups. Each Project has its own Statuses: grouping by status \
        uses the Status category when the Tasks can come from more than one set. statuses in the result has the \
        Statuses of all of them, to look up the statusID of a Task, and labels the labels to look up \
        its labelIDs; epics, milestones and sprints do the same for its epicID, milestoneID and sprintID. \
        blockedTaskIDs has the ids of the Tasks shown that an open Task blocks. A Task with a \
        parentID is a subtask: parents has the parents, also those the filter hides, and progress the completed and \
        the total number of subtasks (without canceled ones) by Task id. Where Projects \
        use estimates, points is the sum of the estimates in a group and in the view (Tasks of other Projects count as \
        1), progress is in points where it says isInPoints, and estimateSettings has the scales by Project id. \
        To find a Task by its \
        text only, use search_tasks. With a subgrouping, subgroupTotals has the count of each of its values over all \
        groups. missingProjects has the Projects of the filter that are in Trash or gone.
        """
    public static let argumentDescriptions = ViewQuery.argumentDescriptions

    /// In JSON its fields are the arguments of the command.
    public var query: ViewQuery

    public init(_ query: ViewQuery = ViewQuery()) {
        self.query = query
    }

    public init(from decoder: any Decoder) throws {
        query = try ViewQuery(from: decoder)
    }

    public func encode(to encoder: any Encoder) throws {
        try query.encode(to: encoder)
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> ViewResult {
        var view = ViewContext(context)
        let filter = try FilterMatcher(query.filter, in: view)
        view.narrow(to: filter)
        let ordering = try query.ordering?.required(in: "ordering") { "Tasks cannot be ordered by “\($0)”." }
        let closed = try query.closed?.required(in: "closed") { "Closed Tasks cannot show for “\($0)”." }
        let properties = try groupings(in: view)

        let closedSince = view.closedSince(closed ?? .week)
        let sorter = TaskSorter(ordering ?? .manual, in: view)
        let tree = view.tree
        var found: [TaskSorter.Ranked] = [], hidden: [Task] = []
        for place in view.state.tasks.inManualOrder {
            // While data is still arriving, a Task whose Status is not here yet does not show.
            guard let task = view.state.tasks[place.id], !task.isInTrash, filter.matches(task),
                  let status = view.state.status(of: task) else { continue }
            // A Task without a closing time (data from before it was recorded) counts as just closed.
            let shows = !status.category.isClosed
                || closedSince.map { (task.closedAt ?? .distantFuture) >= $0 } ?? false
            guard shows else {
                hidden.append(task)
                continue
            }
            let visible = view.state.withVisibleReferences(task, sprints: view.sprints) { tree.parent(of: $0.id) }
            found.append(TaskSorter.Ranked(rank: sorter.rank(of: task, in: status), task: visible))
        }
        let shown = TaskSorter.sorted(found)
        let relationRoles = view.relationRoles
        let epics = view.epics
        let estimateSettings = Dictionary(uniqueKeysWithValues: view.projects.compactMap { project in
            project.estimateSettings.map { (project.id.uuidString, $0) }
        })
        let grouper = TaskGrouper(context: view, filter: filter, showsEmptyGroups: query.showsEmptyGroups ?? false)
        return ViewResult(
            today: view.today, groups: grouper.groups(of: shown, hidden: hidden, by: properties[...]),
            subgroupTotals: properties.count > 1
                ? grouper.totals(of: shown, hidden: hidden, by: properties[1]) : nil,
            count: shown.count, points: view.state.points(of: shown), hiddenClosedCount: hidden.count,
            statuses: view.statuses,
            labels: view.labels, epics: epics.map(EpicSummary.init),
            milestones: epics.flatMap { view.state.milestones(of: $0.id) }.map(MilestoneSummary.init),
            sprints: view.sprints(for: shown),
            blockedTaskIDs: Set(shown.lazy.map(\.id).filter { relationRoles.of($0).contains(.blocked) }),
            parents: Set(shown.compactMap(\.parentID)).compactMap { view.state.tasks[$0] }
                .compactMap(view.state.summary(of:)),
            progress: Self.progress(of: shown, with: tree, in: view.state),
            estimateSettings: estimateSettings.isEmpty ? nil : estimateSettings,
            missingProjects: view.state.missingProjects(of: query.filter))
    }

    /// The progress of the Tasks that have subtasks, by Task id.
    private static func progress(
        of tasks: [Task], with tree: TaskTree, in state: TrackerState
    ) -> [String: TaskProgress] {
        var result: [String: TaskProgress] = [:]
        for task in tasks {
            let subtasks = tree.subtasks(of: task.id)
            guard !subtasks.isEmpty else { continue }
            result[task.id.uuidString] = state.progress(of: subtasks.compactMap { state.tasks[$0] })
        }
        return result
    }

    /// The properties to group by, first level first. Each Project has its own Statuses, so Tasks from more than
    /// one set are grouped by Status category. What counts is where Tasks of the view can be from, not where
    /// they happen to be from now: otherwise a new Task could change the whole board.
    private func groupings(in view: ViewContext) throws(CommandError) -> [TaskProperty] {
        if query.grouping == nil, query.subgrouping != nil {
            throw .validation(
                field: "subgrouping", message: "A second grouping needs a first one: give grouping too.")
        }
        var properties: [TaskProperty] = []
        for (field, choice) in [("grouping", query.grouping), ("subgrouping", query.subgrouping)] {
            guard let choice else { continue }
            let property = try choice.required(in: field) { "Tasks cannot be grouped by “\($0)”." }.property
            properties.append(property == .status && view.sets.count > 1 ? .statusCategory : property)
        }
        return properties
    }
}
