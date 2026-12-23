import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// A board whose columns are divided into rows, the swimlanes. The columns scroll up and down together, under their
/// headers, so that a swimlane stays one row.
struct TrackerLaneBoard: View {
    private let context: TrackerItemContext
    private let lanes: [TaskGroup]
    private let place: TrackerPlace
    @State private var position: ScrollPosition

    init(actions: TaskActionsModel, result: ViewResult, lanes: [TaskGroup]) {
        context = TrackerItemContext(actions: actions, result: result)
        self.lanes = lanes
        place = actions.tracker.place
        _position = State(initialValue: ScrollPosition(x: actions.tracker.scrollOffset()))
    }

    private var columns: [TaskGroup] { context.result.groups }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: Spacing.medium) {
                        ForEach(columns) { column in
                            TrackerGroupHeader(
                                context.header(of: column), placement: .column,
                                onAdd: context.addAction(for: GroupPart(column))
                            )
                            .frame(width: TrackerBoard.columnWidth)
                        }
                    }
                    .padding(.vertical, Spacing.xSmall)
                    LaneRows(context: context, lanes: lanes, columns: columns, place: place)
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

/// The swimlanes one under the other.
private struct LaneRows: View {
    /// The rows share one place to remember how far they are scrolled.
    static let scrollID = "lanes"

    let context: TrackerItemContext
    let lanes: [TaskGroup]
    let columns: [TaskGroup]
    let place: TrackerPlace
    @State private var position: ScrollPosition
    @State private var dropTarget: GroupPart.ID?

    init(context: TrackerItemContext, lanes: [TaskGroup], columns: [TaskGroup], place: TrackerPlace) {
        self.context = context
        self.lanes = lanes
        self.columns = columns
        self.place = place
        _position = State(initialValue: ScrollPosition(y: context.tracker.scrollOffset(ofColumn: Self.scrollID)))
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(lanes) { lane in
                    header(of: lane)
                    cells(of: lane)
                }
            }
            .padding(.bottom, Spacing.large)
        }
        .revealsHighlight(of: context.actions, position: $position)
        .scrollIndicators(.never)
        .scrollPosition($position)
        .remembersScroll(of: place, column: Self.scrollID, in: context.tracker)
    }

    private func header(of lane: TaskGroup) -> some View {
        TrackerGroupHeader(context.header(of: lane), placement: .list)
            // The name stays in sight while the columns scroll sideways.
            .fixedSize()
            .visualEffect { content, geometry in
                content.offset(x: max(0, -geometry.frame(in: .scrollView(axis: .horizontal)).minX))
            }
            .padding(.top, Spacing.medium)
            .padding(.bottom, Spacing.xSmall)
    }

    private func cells(of lane: TaskGroup) -> some View {
        HStack(alignment: .top, spacing: Spacing.medium) {
            ForEach(columns) { column in
                LaneCell(part: column.part(in: lane), context: context, dropTarget: $dropTarget)
                    .frame(width: TrackerBoard.columnWidth)
            }
        }
        // A column shorter than its neighbors takes drops down to the end of the swimlane too.
        .background {
            HStack(spacing: Spacing.medium) {
                ForEach(columns) { column in
                    let part = column.part(in: lane)
                    RoundedRectangle(cornerRadius: Radius.large)
                        .fill(dropTarget == part.id ? ColorRole.dropTarget.color : .clear)
                        .contentShape(Rectangle())
                        .dropsTasks(on: part, of: context.tracker, target: $dropTarget)
                }
            }
        }
    }
}

/// Where a column and a swimlane meet. Tasks dropped on it get the values of both.
private struct LaneCell: View {
    let part: GroupPart
    let context: TrackerItemContext
    @Binding var dropTarget: GroupPart.ID?
    @State private var isHovered = false

    var body: some View {
        LazyVStack(spacing: Spacing.small) {
            ForEach(context.rows(of: part)) { row in
                TrackerItem(
                    row: row.id, content: context.content(of: row.task), actions: context.actions, layout: .board)
            }
            if let add = context.addAction(for: part) {
                // It keeps its room, so that nothing moves as the pointer comes.
                Button("New Task in \(part.group.name), \(part.subgroup?.name ?? "")", systemImage: "plus", action: add)
                    .buttonStyle(TrackerAddButtonStyle())
                    .opacity(isHovered ? 1 : 0)
            }
        }
        .padding(Spacing.xSmall)
        .frame(minHeight: TrackerMetrics.current.rowMinHeight, alignment: .top)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .dropsTasks(on: part, of: context.tracker, target: $dropTarget)
    }
}
