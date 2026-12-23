import OrganaiserCore
import SwiftUI

/// The card menu's "Move to" submenu: every other Status of the Task's own set.
struct MoveMenu: View {
    let task: OrganaiserCore.Task
    let statuses: [Status]
    let move: (Status.ID) -> Void

    var body: some View {
        Menu("Move to") {
            ForEach(statuses.filter { $0.id != task.statusID }) { status in
                Button(status.name) { move(status.id) }
            }
        }
    }
}

/// The note under a group about its Tasks that are closed and not shown, e.g. "3 Tasks completed more than a week
/// ago"; nil when there are none.
/// - Parameter closed: which closed Tasks the view shows.
func olderTasksNote(_ group: TaskGroup, of result: ViewResult, closed: ClosedTasks = .week) -> String? {
    closed.note(leavingOut: group.hiddenClosedCount, of: result.category(of: group))
}
