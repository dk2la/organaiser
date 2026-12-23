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

/// The note under a Completed or Canceled column about older Tasks, e.g. "3 Tasks completed more than 7
/// days ago"; nil when there are none.
func olderTasksNote(_ column: TaskGroup, of board: ViewResult) -> String? {
    let count = column.hiddenClosedCount
    guard count > 0 else { return nil }
    let closed = board.category(of: column) == .canceled ? "canceled" : "completed"
    return "\(count) \(count == 1 ? "Task" : "Tasks") \(closed) more than \(ClosedTasks.daysInWeek) days ago"
}
