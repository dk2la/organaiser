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
                        PhoneTrackerItem(task: task, group: group, items: items, layout: .list)
                            .modifier(RowSwipes(task: task, items: items))
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(ColorRole.background.color)
                            .listRowSeparatorTint(ColorRole.separatorSecondary.color)
                    }
                    .onMove(perform: tracker.canReorder ? { tracker.moveRows($0, to: $1, in: group) } : nil)
                    PhoneOlderTasksNote(group: group, result: items.result)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                } header: {
                    TrackerGroupHeader(
                        items.header(of: group),
                        onAdd: tracker.canCreateTask(in: group) ? { tracker.startNewTask(in: group) } : nil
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
    let task: OrganaiserCore.Task
    let items: PhoneTrackerItems

    func body(content: Content) -> some View {
        content
            .swipeActions(edge: .leading) {
                let isClosed = items.isClosed(task)
                Button(
                    isClosed ? "Reopen" : "Complete", systemImage: isClosed ? "arrow.uturn.backward" : "checkmark"
                ) { _Concurrency.Task { await items.tracker.toggleCompleted(task) } }
                    .tint(ColorRole.trackerSwipeComplete.color)
            }
            // A long swipe does nothing by itself: it should not throw a Task away.
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button("Trash", systemImage: "trash") {
                    _Concurrency.Task { await items.tracker.moveToTrash(task.id) }
                }
                .tint(ColorRole.trackerSwipeTrash.color)
                Button("Planned date", systemImage: "sun.max") { items.edit(task, .plannedDate) }
                    .tint(ColorRole.trackerSwipePlan.color)
            }
    }
}
