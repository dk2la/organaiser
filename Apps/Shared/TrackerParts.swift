import OrganaiserCore

/// The note under a group about its Tasks that are closed and not shown, e.g. "3 Tasks completed more than a week
/// ago"; nil when there are none.
/// - Parameter closed: which closed Tasks the view shows.
func olderTasksNote(_ group: TaskGroup, of result: ViewResult, closed: ClosedTasks = .week) -> String? {
    closed.note(leavingOut: group.hiddenClosedCount, of: result.category(of: group))
}
