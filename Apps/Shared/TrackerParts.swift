import Combine
import OrganaiserCore
import SwiftUI

/// The note under a group about its Tasks that are closed and not shown, e.g. "3 Tasks completed more than a week
/// ago"; nil when there are none.
/// - Parameter closed: which closed Tasks the view shows.
func olderTasksNote(_ group: TaskGroup, of result: ViewResult, closed: ClosedTasks = .week) -> String? {
    closed.note(leavingOut: group.hiddenClosedCount, of: result.category(of: group))
}

extension View {
    /// Loads the open view when it, the Tracker data or the day changes. Also while another Area is shown, for the
    /// Projects and the count of Today in the list of views.
    func keepsUpToDate(_ tracker: TrackerModel) -> some View {
        task { await tracker.followUpdates() }
            .task(id: tracker.request) { await tracker.refresh() }
            .onReceive(
                NotificationCenter.default.publisher(for: .NSCalendarDayChanged)
                    .merge(with: NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange))
                    .receive(on: DispatchQueue.main)
            ) { _ in _Concurrency.Task { await tracker.refresh() } }
    }
}
