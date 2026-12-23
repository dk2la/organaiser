import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// A view as a list: rows under the header of their group. Swiping right completes a Task, swiping left offers the
/// Planned date and Trash, and in the Manual order a row can be dragged to another place in its group.
struct PhoneTrackerList: View {
    let items: PhoneTrackerItems

    private var tracker: TrackerModel { items.tracker }

    var body: some View {
        List {
            ForEach(items.result.groups) { group in
                Section {
                    ForEach(group.tasks) { task in
                        let row = TaskActionsModel.Row(group: group.id, task: task.id)
                        PhoneTrackerItem(task: task, row: row, items: items, layout: .list)
                            .modifier(RowSwipes(row: row, isClosed: items.isClosed(task), actions: items.actions))
                            .moveDisabled(items.isClosed(task))
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(ColorRole.background.color)
                            .listRowSeparatorTint(ColorRole.separatorSecondary.color)
                    }
                    .onMove(perform: items.onMove(in: group))
                    PhoneOlderTasksNote(group: group, result: items.result)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                } header: {
                    TrackerGroupHeader(
                        items.header(of: group),
                        onAdd: tracker.canCreateTask(in: group) ? { items.actions.startNewTask(in: group) } : nil
                    )
                    .listRowInsets(EdgeInsets())
                }
                .listSectionSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .listSectionSpacing(0)
        .environment(\.defaultMinListRowHeight, 0)
        .contentMargins(.bottom, CaptureButtonStyle.floatingContentClearance, for: .scrollContent)
        .animation(.default, value: items.result.groups.map { $0.tasks.map(\.id) })
    }
}

private struct RowSwipes: ViewModifier {
    let row: TaskActionsModel.Row
    let isClosed: Bool
    let actions: TaskActionsModel

    func body(content: Content) -> some View {
        content
            .swipeActions(edge: .leading) {
                Button(
                    isClosed ? "Reopen" : "Complete", systemImage: isClosed ? "arrow.uturn.backward" : "checkmark"
                ) { actions.toggleCompleted(on: row) }
                    .tint(ColorRole.trackerSwipeComplete.color)
            }
            // A long swipe does nothing by itself: it should not throw a Task away.
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button("Trash", systemImage: "trash") { actions.perform(.moveToTrash, on: row) }
                    .tint(ColorRole.trackerSwipeTrash.color)
                Button("Planned date", systemImage: "sun.max") { actions.perform(.setPlannedDate, on: row) }
                    .tint(ColorRole.trackerSwipePlan.color)
            }
    }
}
