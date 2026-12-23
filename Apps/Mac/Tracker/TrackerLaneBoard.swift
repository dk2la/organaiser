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
    @State private var appeared = AppearedLanes()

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
                    header(of: lane).id(lane.id)
                    cells(of: lane)
                        .onAppear { appeared.ids.insert(lane.id) }
                        .onDisappear { appeared.ids.remove(lane.id) }
                }
            }
            .padding(.bottom, Spacing.large)
        }
        .modifier(LaneRevealer(actions: context.actions, lanes: lanes, appeared: appeared, position: $position))
        .scrollIndicators(.never)
        .scrollPosition($position)
        .remembersScroll(of: place, column: Self.scrollID, in: context.tracker)
    }

    private func header(of lane: TaskGroup) -> some View {
        TrackerGroupHeader(context.header(of: lane), placement: .column)
            // The name stays in sight while the columns scroll sideways.
            .fixedSize()
            .visualEffect { content, geometry in
                content.offset(x: max(0, -geometry.frame(in: .scrollView(axis: .horizontal)).minX))
            }
            .padding(.vertical, Spacing.xSmall)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { Divider() }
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

/// The swimlanes that are laid out now. Not observed: nothing is drawn by it.
@MainActor
private final class AppearedLanes {
    var ids: Set<TaskGroup.ID> = []
}

/// Scrolls to the highlighted card. A card can be found only once its swimlane is laid out, so the board goes to the
/// swimlane first when that is out of sight.
private struct LaneRevealer: ViewModifier {
    let actions: TaskActionsModel
    let lanes: [TaskGroup]
    let appeared: AppearedLanes
    @Binding var position: ScrollPosition

    func body(content: Content) -> some View {
        ScrollViewReader { reader in
            content.onChange(of: actions.reveal) {
                switch actions.takeReveal() {
                case .row(let row): reveal(row, with: reader)
                case .start: position.scrollTo(edge: .top)
                case nil: break
                }
            }
        }
    }

    private func reveal(_ row: TaskActionsModel.Row, with reader: ScrollViewProxy) {
        let part = actions.selection.groups.first { $0.id == row.group }
        guard let part, lanes.indices.contains(part.lane) else { return }
        let lane = lanes[part.lane].id
        let isLaidOut = appeared.ids.contains(lane)
        // The name of the swimlane comes into sight with its first card.
        if !isLaidOut || part.tasks.first == row.task { reader.scrollTo(lane) }
        guard !isLaidOut else { return reader.scrollTo(row) }
        _Concurrency.Task {
            try? await _Concurrency.Task.sleep(for: .milliseconds(20))
            reader.scrollTo(row)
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
