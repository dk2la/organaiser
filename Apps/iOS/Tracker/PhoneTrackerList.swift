import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// A view as a list: rows under the header of their group. Swiping right completes a Task, swiping left offers the
/// Planned date and Trash, and in the Manual order a row can be dragged to another place in its group or, when
/// the groups are divided again, in its part.
struct PhoneTrackerList: View {
    let items: TrackerItemContext

    var body: some View {
        List {
            ForEach(items.result.groups) { group in
                Section {
                    ForEach(group.parts) { rows(of: $0) }
                    PhoneOlderTasksNote(group: group, items: items)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                } header: {
                    if group.hasHeader {
                        TrackerGroupHeader(items.header(of: group), onAdd: items.addAction(for: GroupPart(group)))
                            .listRowInsets(EdgeInsets())
                    }
                }
                .listSectionSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .listSectionSpacing(0)
        .environment(\.defaultMinListRowHeight, 0)
        .contentMargins(.bottom, CaptureButtonStyle.floatingContentClearance, for: .scrollContent)
        .animation(.default, value: items.result.groups.flatMap(\.parts).map { $0.tasks.map(\.id) })
    }

    @ViewBuilder
    private func rows(of part: GroupPart) -> some View {
        PhonePartHeader(part: part, items: items)
        ForEach(part.tasks) { task in
            let row = TaskActionsModel.Row(group: part.id, task: task.id)
            PhoneTrackerItem(task: task, row: row, items: items, layout: .list)
                .modifier(RowSwipes(row: row, isClosed: items.isClosed(task), actions: items.actions))
                .moveDisabled(items.isClosed(task))
                .listRowInsets(EdgeInsets())
                .listRowBackground(ColorRole.background.color)
                .listRowSeparatorTint(ColorRole.separatorSecondary.color)
        }
        .onMove(perform: items.onMove(in: part))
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
            // A long swipe does nothing by itself: it should not throw a Task away. The words are short to fit;
            // VoiceOver reads the names of the actions.
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button("Trash", systemImage: "trash") { actions.perform(.moveToTrash, on: row) }
                    .accessibilityLabel(AppAction.moveToTrash.title)
                    .tint(ColorRole.trackerSwipeTrash.color)
                Button("Planned date", systemImage: "sun.max") { actions.perform(.setPlannedDate, on: row) }
                    .accessibilityLabel(AppAction.setPlannedDate.title)
                    .tint(ColorRole.trackerSwipePlan.color)
            }
    }
}
