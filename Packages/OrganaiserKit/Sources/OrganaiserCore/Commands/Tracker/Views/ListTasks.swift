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
        its labelIDs; epics and milestones do the same for its epicID and milestoneID. \
        blockedTaskIDs has the ids of the Tasks shown that an open Task blocks. A Task with a \
        parentID is a subtask: parents has the parents, also those the filter hides, and progress the completed and \
        the total number of subtasks (without canceled ones) by Task id. To find a Task by its \
        text only, use search_tasks.
        """
    public static let argumentDescriptions = [
        "filter": "Only Tasks that pass these conditions; omit for every Task.",
        "grouping": """
            The property to group by; omit for one group. A group has the value of the property as in a condition \
            (no value for Tasks without one).
            """,
        "subgrouping": "A second property to divide each group by. The Tasks are then in the subgroups.",
        "ordering": """
            The order within a group: manual (default; the user's own order, which starts oldest first and changes \
            with reorder_tasks; closed Tasks last, the latest closed first), priority (urgent first), deadline or \
            plannedDate (earliest first), created or updated (latest first) or status (as on the board). \
            Tasks without a value come last.
            """,
        "closed": """
            How long completed and canceled Tasks show after closing: day, week (default), month, all or none. \
            hiddenClosedCount says how many are left out.
            """,
        "showsEmptyGroups": "true also returns groups without Tasks, where the property has a fixed list of values."
    ]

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
        var shown: [Task] = [], hidden: [Task] = []
        for task in view.state.tasks.values where !task.isInTrash && filter.matches(task) {
            // While data is still arriving, a Task whose Status is not here yet does not show.
            guard let status = view.state.status(of: task) else { continue }
            // A Task without a closing time (data from before it was recorded) counts as just closed.
            let shows = !status.category.isClosed
                || closedSince.map { (task.closedAt ?? .distantFuture) >= $0 } ?? false
            guard shows else {
                hidden.append(task)
                continue
            }
            var visible = view.state.withVisibleEpic(view.state.withVisibleLabels(task))
            visible.parentID = view.tree.parent(of: task.id)
            shown.append(visible)
        }
        shown = TaskSorter(ordering ?? .manual, in: view).sorted(shown)
        let epics = view.epics
        let grouper = TaskGrouper(context: view, filter: filter, showsEmptyGroups: query.showsEmptyGroups ?? false)
        return ViewResult(
            today: view.today, groups: grouper.groups(of: shown, hidden: hidden, by: properties[...]),
            count: shown.count, hiddenClosedCount: hidden.count, statuses: view.statuses,
            labels: view.labels, epics: epics.map(EpicSummary.init),
            milestones: epics.flatMap { view.state.milestones(of: $0.id) }.map(MilestoneSummary.init),
            blockedTaskIDs: Set(shown.lazy.map(\.id).filter { view.relationRoles.of($0).contains(.blocked) }),
            parents: Set(shown.compactMap(\.parentID)).compactMap { view.state.tasks[$0] }
                .compactMap(view.state.summary(of:)),
            progress: Self.progress(of: shown, in: view))
    }

    /// The progress of the Tasks that have subtasks, by Task id.
    private static func progress(of tasks: [Task], in view: ViewContext) -> [String: TaskProgress] {
        var result: [String: TaskProgress] = [:]
        for task in tasks {
            let subtasks = view.tree.subtasks(of: task.id)
            guard !subtasks.isEmpty else { continue }
            result[task.id.uuidString] = view.state.progress(of: subtasks.compactMap { view.state.tasks[$0] })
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
