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

    init(group: TaskGroup, context: TrackerItemContext, place: TrackerPlace) {
        self.group = group
        self.context = context
        self.place = place
        _position = State(initialValue: ScrollPosition(y: context.tracker.scrollOffset(ofColumn: group.id)))
    }

    private var tracker: TrackerModel { context.tracker }
    private var part: GroupPart { GroupPart(group) }

    var body: some View {
        VStack(spacing: 0) {
            TrackerGroupHeader(context.header(of: group), placement: .column, onAdd: context.addAction(for: part))
                .padding(.vertical, Spacing.xSmall)
                .contentShape(Rectangle())
                .dropsTasks(on: DropArea(part, .header), of: context.actions)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(context.rows(of: part)) { TrackerCard(row: $0, part: part, context: context) }
                    OlderTasksNote(group: group, context: context)
                        .padding(Spacing.medium)
                }
                .frame(minHeight: DropLine.thickness, alignment: .top)
                .showsFirstDropLine(in: part, of: context.actions)
                .padding(.bottom, Spacing.large)
            }
            .showsDropRefusal(in: part, of: context.actions)
            .revealsHighlight(of: context.actions, column: group.id, position: $position)
            // A scroll bar per column would be louder than the cards, and with a mouse it takes their room.
            .scrollIndicators(.never)
            .scrollPosition($position)
            .remembersScroll(of: place, column: group.id, in: tracker)
        }
        .padding(.horizontal, Spacing.xSmall)
        .frame(maxHeight: .infinity, alignment: .top)
        .background {
            if context.actions.dropMark?.highlightsHeader(of: part) == true {
                RoundedRectangle(cornerRadius: Radius.large).fill(ColorRole.dropTarget.color)
            }
        }
        .contentShape(Rectangle())
        .dropsTasks(on: DropArea(part, .rest), of: context.actions)
    }
}

/// A card with its share of the space between the cards, so that a Task can be dropped anywhere between two.
struct TrackerCard: View {
    private static let gap = Spacing.small

    let row: TrackerItemRow
    let part: GroupPart
    let context: TrackerItemContext

    var body: some View {
        TrackerItem(row: row.id, content: context.content(of: row.task), actions: context.actions, layout: .board)
            .showsDropLine(at: row.task.id, in: part, of: context.actions, gap: Self.gap)
            .padding(.vertical, Self.gap / 2)
            .contentShape(Rectangle())
            .dropsTasks(on: DropArea(part, .row(row.task.id)), of: context.actions)
    }
}
