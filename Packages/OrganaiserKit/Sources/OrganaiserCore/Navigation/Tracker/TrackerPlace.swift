/// A view the Tracker can open from its sidebar.
public enum TrackerViewID: Hashable, Sendable {
    case today
    case allTasks
    /// Tasks without a Project.
    case withoutProject
    /// Kept by id, so the view stays open when the Project key changes.
    case project(Project.ID)
    /// The Tasks of an epic. With its Project, so that they are grouped by the Statuses of that one.
    case epic(Epic.ID, project: Project.ID)
    /// The Tasks of a sprint by its number, which also names one that is over.
    case sprint(Int, project: Project.ID)
    case saved(SavedView.ID)

    /// What the view always filters by; the user cannot remove it. The filter of a Saved view is the user's own.
    var base: TaskFilter? {
        switch self {
        case .today: ViewQuery.today().filter
        case .allTasks, .saved: nil
        case .withoutProject: .project(nil)
        case .project(let id): .project(id.uuidString)
        case .epic(let id, let project): .every(of: [.project(project.uuidString), .epic(id.uuidString)])
        case .sprint(let number, let project):
            .every(of: [.project(project.uuidString), .sprint(Sprint.id(number, of: project).uuidString)])
        }
    }

    /// What the view looks like before the user changes anything: a list, grouped by Status, except for Today.
    /// (A Saved view has settings of its own.)
    var settings: ViewSettings {
        if case .epic = self { return .tasksOfEpic }
        // A sprint shows all that was done in it, however long ago.
        if case .sprint = self { return ViewSettings(query: ViewQuery(grouping: .status, closed: .all)) }
        guard self == .today else { return ViewSettings(query: ViewQuery(grouping: .status)) }
        var query = ViewQuery.today()
        query.filter = nil
        return ViewSettings(query: query)
    }
}

/// What fills the Tracker's screen: a view in one of its layouts.
public struct TrackerPlace: Hashable, Sendable {
    public var view: TrackerViewID
    public var layout: ViewLayout
}

extension ViewResult {
    /// The result as `layout` shows it. A board has its columns in the order of the work. A list starts with what
    /// is under way, so the Backlog, often the longest, does not push it down.
    func arranged(for layout: ViewLayout) -> ViewResult {
        var result = self
        // Swimlanes stand below each other, like the groups of a list.
        result.subgroupTotals = subgroupTotals.map(inListOrder)
        guard layout == .list else { return result }
        result.groups = inListOrder(groups)
        for index in result.groups.indices {
            result.groups[index].subgroups = result.groups[index].subgroups.map(inListOrder)
        }
        return result
    }

    private func inListOrder(_ groups: [TaskGroup]) -> [TaskGroup] {
        let ranks = groups.map { category(of: $0).flatMap(Self.listOrder.firstIndex(of:)) ?? 0 }
        return groups.enumerated()
            .sorted { (ranks[$0.offset], $0.offset) < (ranks[$1.offset], $1.offset) }
            .map(\.element)
    }

    /// The first group with Tasks in the order a list has them, so that a board starts with what is under way.
    var columnToStartWith: TaskGroup.ID? {
        (arranged(for: .list).groups.first { !$0.allTasks.isEmpty } ?? groups.first)?.id
    }

    private static let listOrder: [StatusCategory] = [.started, .unstarted, .backlog, .completed, .canceled]
}
