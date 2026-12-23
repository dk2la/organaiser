import OrganaiserCore
import OrganaiserDesign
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

    /// Takes back `notice`, which this view shows, after five seconds.
    func goesAway(_ notice: String, of actions: TaskActionsModel) -> some View {
        task(id: notice) {
            try? await _Concurrency.Task.sleep(for: .seconds(5))
            if !_Concurrency.Task.isCancelled { actions.notice = nil }
        }
    }
}

/// What a view without Tasks shows.
struct TrackerEmptyView: View {
    let actions: TaskActionsModel
    let hiddenClosedCount: Int

    var body: some View {
        let tracker = actions.tracker
        let content = TrackerEmptyContent(
            view: tracker.view, sprint: tracker.sprintPhase, hasFilter: tracker.options.hasFilter,
            hiddenClosedCount: hiddenClosedCount)
        ContentUnavailableView {
            Label(content.title, systemImage: content.systemImage)
        } description: {
            Text(content.message)
        } actions: {
            if tracker.options.hasFilter {
                Button("Remove Filters") { tracker.options.clearFilter() }
            }
            if content.offersNewTask {
                Button(AppAction.newTask.title) { actions.startNewTask() }
            }
        }
        .frame(maxHeight: .infinity)
    }
}
