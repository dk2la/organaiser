import OrganaiserCore
import OrganaiserDesign

/// What the rows and cards of a view need besides their Task, on the Mac and the iPhone.
@MainActor
struct TrackerItemContext {
    let actions: TaskActionsModel
    let result: ViewResult
    private let days: RelativeDays
    private let items: TaskItemSource

    var tracker: TrackerModel { actions.tracker }

    init(actions: TaskActionsModel, result: ViewResult) {
        self.actions = actions
        self.result = result
        days = RelativeDays(today: result.today, timeZone: .current, locale: .current)
        items = TaskItemSource(
            result, of: actions.tracker.view, settings: actions.tracker.options.settings,
            projects: actions.tracker.projects, on: days)
    }

    func content(of task: OrganaiserCore.Task) -> TaskItemContent {
        items.content(of: task)
    }

    func header(of group: TaskGroup) -> TrackerGroupHeaderContent {
        TrackerGroupHeaderContent(group, in: result, on: days)
    }

    /// What the `+` of a group or of a part of one does; nil when it takes no new Task.
    func addAction(for part: GroupPart) -> (() -> Void)? {
        tracker.canCreateTask(in: part) ? { actions.startNewTask(in: part) } : nil
    }
}
