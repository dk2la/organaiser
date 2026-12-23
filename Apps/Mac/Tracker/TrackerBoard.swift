import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// A view as a board: a column for each group, side by side. The columns scroll on their own, under their headers.
struct TrackerBoard: View {
    static let columnWidth: CGFloat = 280

    private let context: TrackerItemContext
    private let place: TrackerPlace
    @State private var position: ScrollPosition

    init(actions: TaskActionsModel, result: ViewResult) {
        context = TrackerItemContext(actions: actions, result: result)
        place = actions.tracker.place
        _position = State(initialValue: ScrollPosition(x: actions.tracker.scrollOffset()))
    }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Spacing.xSmall) {
                    ForEach(context.result.groups) { group in
                        TrackerColumn(group: group, context: context, place: place)
                            .frame(width: Self.columnWidth)
                    }
                }
                .padding(.horizontal, Spacing.medium)
            }
            .scrollPosition($position)
            .onScrollGeometryChange(for: Double.self) { geometry in
                geometry.contentOffset.x + geometry.contentInsets.leading
            } action: { _, offset in
                context.tracker.rememberScroll(offset, of: place)
            }
            .onChange(of: context.actions.reveal) { _, reveal in
                if let reveal { reader.scrollTo(reveal.group) }
            }
        }
    }
}

/// One column. Tasks dropped anywhere on it get the value of its group.
private struct TrackerColumn: View {
    let group: TaskGroup
    let context: TrackerItemContext
    let place: TrackerPlace
    @State private var position: ScrollPosition
    @State private var dropTarget: TaskGroup.ID?

    init(group: TaskGroup, context: TrackerItemContext, place: TrackerPlace) {
        self.group = group
        self.context = context
        self.place = place
        _position = State(initialValue: ScrollPosition(y: context.tracker.scrollOffset(ofColumn: group.id)))
    }

    private var tracker: TrackerModel { context.tracker }

    var body: some View {
        VStack(spacing: 0) {
            TrackerGroupHeader(context.header(of: group), placement: .column, onAdd: context.addAction(for: group))
                .padding(.vertical, Spacing.xSmall)
            ScrollView {
                LazyVStack(spacing: Spacing.small) {
                    if tracker.newTask != nil, tracker.newTaskGroup == group.id {
                        NewTaskRow(tracker: tracker, group: group.id)
                    }
                    ForEach(context.rows(of: group)) { row in
                        TrackerItem(
                            row: row.id, content: context.content(of: row.task), actions: context.actions,
                            layout: .board)
                    }
                    OlderTasksNote(group: group, result: context.result)
                        .padding(Spacing.medium)
                }
                .padding(.bottom, Spacing.large)
            }
            .revealsHighlight(of: context.actions, column: group.id, position: $position)
            // A scroll bar per column would be louder than the cards, and with a mouse it takes their room.
            .scrollIndicators(.never)
            .scrollPosition($position)
            .remembersScroll(of: place, column: group.id, in: tracker)
            // The new Task's field opens at the top of its column.
            .onChange(of: tracker.newTaskGroup) { _, newTaskGroup in
                if newTaskGroup == group.id { position.scrollTo(edge: .top) }
            }
        }
        .padding(.horizontal, Spacing.xSmall)
        .frame(maxHeight: .infinity, alignment: .top)
        .background {
            if dropTarget == group.id {
                RoundedRectangle(cornerRadius: Radius.large).fill(ColorRole.dropTarget.color)
            }
        }
        .contentShape(Rectangle())
        .dropsTasks(on: group, of: tracker, target: $dropTarget)
    }
}
