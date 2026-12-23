import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// A view as a list: rows under the header of their group, which stays at the top while its rows scroll by.
struct TrackerList: View {
    private let context: TrackerItemContext
    private let place: TrackerPlace
    @State private var position: ScrollPosition
    @State private var dropTarget: TaskGroup.ID?

    init(actions: TaskActionsModel, result: ViewResult) {
        context = TrackerItemContext(actions: actions, result: result)
        place = actions.tracker.place
        _position = State(initialValue: ScrollPosition(y: actions.tracker.scrollOffset()))
    }

    private var tracker: TrackerModel { context.tracker }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                    ForEach(context.result.groups) { group in
                        Section {
                            rows(of: group)
                        } header: {
                            header(of: group)
                        }
                    }
                }
                .padding(.horizontal, Spacing.medium)
                .padding(.bottom, Spacing.large)
            }
            .revealsHighlight(of: context.actions, position: $position)
            .scrollPosition($position)
            .remembersScroll(of: place, column: nil, in: tracker)
            // The header of a group stays in sight when its first rows do not, and the field opens above them.
            .task(id: tracker.newTaskGroup) {
                guard tracker.newTaskGroup != nil else { return }
                // The field can be scrolled to only once it is laid out.
                try? await _Concurrency.Task.sleep(for: .milliseconds(20))
                reader.scrollTo(NewTaskRow.scrollID, anchor: .center)
            }
        }
    }

    @ViewBuilder
    private func rows(of group: TaskGroup) -> some View {
        if tracker.newTask != nil, tracker.newTaskGroup == group.id {
            NewTaskRow(tracker: tracker, group: group.id)
                .padding(.vertical, Spacing.xSmall)
                .id(NewTaskRow.scrollID)
        }
        ForEach(context.rows(of: group)) { row in
            TrackerItem(
                row: row.id, content: context.content(of: row.task), actions: context.actions, layout: .list)
                .background(dropTarget == group.id ? ColorRole.dropTarget.color : .clear)
                .dropsTasks(on: group, of: tracker, target: $dropTarget)
        }
        OlderTasksNote(group: group, result: context.result)
            .padding(.horizontal, Spacing.medium)
            .padding(.vertical, Spacing.medium)
    }

    private func header(of group: TaskGroup) -> some View {
        TrackerGroupHeader(
            context.header(of: group), isDropTarget: dropTarget == group.id, onAdd: context.addAction(for: group)
        )
        .padding(.top, Spacing.medium)
        // The rows pass behind the header, also behind the gap above it and its round corners.
        .background(ColorRole.background.color)
        .dropsTasks(on: group, of: tracker, target: $dropTarget)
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
