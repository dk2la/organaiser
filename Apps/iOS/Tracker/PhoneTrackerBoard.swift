import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// A view as a board: one column fills the screen. Swiping sideways or tapping its name in the strip on top goes
/// to another one. Cards have no swipes of their own, which would take the gesture from the board; what the rows
/// of the list do by swiping is in the menu of a long press.
struct PhoneTrackerBoard: View {
    let items: TrackerItemContext

    private var tracker: TrackerModel { items.tracker }

    private var shownColumn: Binding<TaskGroup.ID?> {
        Binding { tracker.shownColumn } set: { if let column = $0 { tracker.showColumn(column) } }
    }

    var body: some View {
        VStack(spacing: 0) {
            strip
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(items.result.groups) { group in
                        PhoneTrackerColumn(group: group, items: items)
                            .containerRelativeFrame(.horizontal)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: shownColumn)
            .scrollIndicators(.never)
        }
        .background(ColorRole.surface.color)
    }

    private var strip: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: Spacing.tiny) {
                    ForEach(items.result.groups) { group in
                        Button {
                            withAnimation { tracker.showColumn(group.id) }
                        } label: {
                            TrackerColumnTab(items.header(of: group), isShown: group.id == tracker.shownColumn)
                        }
                        .buttonStyle(.plain)
                        .id(group.id)
                    }
                }
                .padding(.horizontal, Spacing.medium)
            }
            .scrollIndicators(.never)
            .onChange(of: tracker.shownColumn, initial: true) { old, column in
                withAnimation(old == column ? nil : .default) { reader.scrollTo(column, anchor: .center) }
            }
        }
        .sensoryFeedback(.selection, trigger: tracker.shownColumn)
    }
}

/// One column of the board. Swimlanes are parts of it, one under the other.
private struct PhoneTrackerColumn: View {
    let group: TaskGroup
    let items: TrackerItemContext

    var body: some View {
        List {
            ForEach(group.parts) { cards(of: $0) }
            PhoneOlderTasksNote(group: group, items: items)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 0)
        .contentMargins(.bottom, CaptureButtonStyle.floatingContentClearance, for: .scrollContent)
        .overlay {
            if group.parts.allSatisfy(\.tasks.isEmpty) {
                Text("No Tasks")
                    .font(TextRole.callout.font)
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
            }
        }
        .animation(.default, value: group.parts.map { $0.tasks.map(\.id) })
    }

    @ViewBuilder
    private func cards(of part: GroupPart) -> some View {
        PhonePartHeader(part: part, items: items)
        ForEach(part.tasks) { task in
            let row = TaskActionsModel.Row(group: part.id, task: task.id)
            PhoneTrackerItem(task: task, row: row, items: items, layout: .board)
                .moveDisabled(items.isClosed(task))
                .accessibilityAction(named: items.isClosed(task) ? "Reopen" : "Complete") {
                    items.actions.toggleCompleted(on: row)
                }
                .listRowInsets(EdgeInsets(
                    top: Spacing.xSmall, leading: Spacing.xLarge, bottom: Spacing.xSmall,
                    trailing: Spacing.xLarge))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
        .onMove(perform: items.onMove(in: part))
    }
}
