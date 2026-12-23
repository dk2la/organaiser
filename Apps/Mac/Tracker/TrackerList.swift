import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// A view as a list: rows under the header of their group, which stays at the top while its rows scroll by.
struct TrackerList: View {
    private let context: TrackerItemContext
    private let place: TrackerPlace
    @State private var position: ScrollPosition

    init(actions: TaskActionsModel, result: ViewResult) {
        context = TrackerItemContext(actions: actions, result: result)
        place = actions.tracker.place
        _position = State(initialValue: ScrollPosition(y: actions.tracker.scrollOffset()))
    }

    private var tracker: TrackerModel { context.tracker }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                ForEach(context.result.groups) { group in
                    Section {
                        rows(of: group)
                    } header: {
                        if group.hasHeader { header(of: group) }
                    }
                }
            }
            .padding(.horizontal, Spacing.medium)
            .padding(.bottom, Spacing.large)
        }
        .revealsHighlight(of: context.actions, position: $position)
        .scrollPosition($position)
        .remembersScroll(of: place, column: nil, in: tracker)
    }

    @ViewBuilder
    private func rows(of group: TaskGroup) -> some View {
        ForEach(group.parts) { part in
            if let subgroup = part.subgroup { header(of: subgroup, part: part) }
            ForEach(context.rows(of: part)) { row in
                TrackerItem(
                    row: row.id, content: context.content(of: row.task), actions: context.actions, layout: .list)
                    .background(context.actions.dropMark?.fills(part) == true ? ColorRole.dropTarget.color : .clear)
                    .showsDropLine(at: row.task.id, in: part, of: context.actions)
                    .takesDrop(on: DropArea(part, .row(row.task.id)), of: context.actions)
            }
        }
        OlderTasksNote(group: group, context: context)
            .padding(.horizontal, Spacing.medium)
            .padding(.vertical, Spacing.medium)
    }

    /// The header of a part of a group, which scrolls with its rows.
    private func header(of subgroup: TaskGroup, part: GroupPart) -> some View {
        TrackerGroupHeader(
            context.header(of: subgroup), placement: .part, onAdd: context.addAction(for: part)
        )
        .background(isHeaderLit(of: part) ? ColorRole.dropTarget.color : .clear)
        .takesDrop(on: DropArea(part, .header), of: context.actions)
    }

    private func header(of group: TaskGroup) -> some View {
        TrackerGroupHeader(
            context.header(of: group), isDropTarget: isHeaderLit(of: GroupPart(group)),
            onAdd: context.addAction(for: GroupPart(group))
        )
        .padding(.top, Spacing.medium)
        // The rows pass behind the header, also behind the gap above it and its round corners.
        .background(ColorRole.background.color)
        .showsFirstDropLine(in: GroupPart(group), of: context.actions, at: .bottom)
        .takesDrop(on: DropArea(GroupPart(group), .header), of: context.actions)
    }

    private func isHeaderLit(of part: GroupPart) -> Bool {
        context.actions.dropMark?.highlightsHeader(of: part) == true
    }
}

private extension View {
    /// Takes dragged Tasks, or says here why not.
    func takesDrop(on area: DropArea, of actions: TaskActionsModel) -> some View {
        showsDropRefusal(at: area, of: actions).dropsTasks(on: area, of: actions)
    }
}

/// The Tasks found by the search, in one list without groups.
struct TrackerSearchResults: View {
    let actions: TaskActionsModel
    @State private var position = ScrollPosition()

    var body: some View {
        let search = actions.tracker.search
        if let message = search.errorMessage {
            Text(message).foregroundStyle(ColorRole.danger.color)
        } else if search.results.isEmpty {
            ContentUnavailableView.search(text: search.text)
        } else {
            let days = RelativeDays.current()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(search.results.map(FoundTask.init)) { found in
                        TrackerItem(
                            row: found.id, content: content(of: found.result, on: days), actions: actions,
                            layout: .list)
                    }
                }
                .padding(Spacing.medium)
            }
            .revealsHighlight(of: actions, position: $position)
            .scrollPosition($position)
        }
    }

    private struct FoundTask: Identifiable {
        let result: TaskSearchResult
        var id: TaskActionsModel.Row { .init(group: TaskActionsModel.searchGroup, task: result.id) }
    }

    private func content(of result: TaskSearchResult, on days: RelativeDays) -> TaskItemContent {
        // The Status is the only one known here, so a Started one shows half full.
        var content = TaskItemContent(task: result.task, status: result.status, in: [result.status], on: days)
        content.add(.earlierKeys(result.task.aliases ?? []))
        return content
    }
}

extension View {
    /// Tells the model how far this scroll view is scrolled, so it can start there next time.
    func remembersScroll(of place: TrackerPlace, column: TaskGroup.ID?, in tracker: TrackerModel) -> some View {
        onScrollGeometryChange(for: Double.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top
        } action: { _, offset in
            tracker.rememberScroll(offset, of: place, column: column)
        }
    }

    /// Scrolls so that the Task the keyboard has just highlighted is in sight.
    /// - Parameter column: nil for a list.
    func revealsHighlight(
        of actions: TaskActionsModel, column: TaskGroup.ID? = nil, position: Binding<ScrollPosition>
    ) -> some View {
        modifier(HighlightRevealer(actions: actions, column: column, position: position))
    }
}

private struct HighlightRevealer: ViewModifier {
    let actions: TaskActionsModel
    let column: TaskGroup.ID?
    @Binding var position: ScrollPosition

    func body(content: Content) -> some View {
        ScrollViewReader { reader in
            content
                .onChange(of: actions.reveal) { reveal(with: reader) }
                // A column that was out of sight until now can be scrolled only once it is laid out.
                .task {
                    try? await _Concurrency.Task.sleep(for: .milliseconds(20))
                    reveal(with: reader)
                }
        }
    }

    private func reveal(with reader: ScrollViewProxy) {
        switch actions.takeReveal(in: column) {
        case .row(let row): reader.scrollTo(row)
        case .start: position.scrollTo(edge: .top)
        case nil: break
        }
    }
}
