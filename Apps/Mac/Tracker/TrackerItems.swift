import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// What the rows and cards of a view need besides their Task.
@MainActor
struct TrackerItemContext {
    let tracker: TrackerModel
    let result: ViewResult
    let days: RelativeDays

    init(tracker: TrackerModel, result: ViewResult) {
        self.tracker = tracker
        self.result = result
        days = RelativeDays(today: result.today, timeZone: .current, locale: .current)
    }

    func content(of task: OrganaiserCore.Task) -> TaskItemContent {
        TaskItemContent(task: task, status: result.status(of: task), in: result.statuses, on: days)
    }

    func header(of group: TaskGroup) -> TrackerGroupHeaderContent {
        TrackerGroupHeaderContent(group, in: result, on: days)
    }

    /// What the `+` of a group does; nil when the group takes no new Task.
    func addAction(for group: TaskGroup) -> (() -> Void)? {
        tracker.canCreateTask(in: group) ? { tracker.startNewTask(in: group) } : nil
    }
}

/// A Task as a row of the list or a card of the board, with what both can do: open on a click, be dragged to
/// another group, and the right-click menu.
struct TrackerItem: View {
    let task: OrganaiserCore.Task
    let context: TrackerItemContext
    let layout: ViewLayout
    @State private var isHovered = false

    private var tracker: TrackerModel { context.tracker }

    var body: some View {
        item(state: state)
            .onHover { isHovered = $0 }
            .onTapGesture { open() }
            .draggable(task.id.uuidString) {
                TaskBoardCard(context.content(of: task)).frame(width: TrackerBoard.columnWidth)
            }
            .contextMenu {
                Button(AppAction.openTask.title) { open() }
                MoveMenu(task: task, statuses: context.result.statuses(for: task)) { status in
                    _Concurrency.Task { await tracker.move(task.id, to: status) }
                }
                Divider()
                Button(AppAction.moveToTrash.title, role: .destructive) {
                    _Concurrency.Task { await tracker.moveToTrash(task.id) }
                }
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { open() }
    }

    @ViewBuilder
    private func item(state: TrackerItemState) -> some View {
        switch layout {
        case .list: TaskRow(context.content(of: task), state: state)
        case .board: TaskBoardCard(context.content(of: task), state: state)
        }
    }

    private var state: TrackerItemState {
        var state: TrackerItemState = isHovered ? .hovered : []
        if tracker.openTask == task.id { state.insert(.highlighted) }
        return state
    }

    private func open() { tracker.open(task: task.id) }
}

/// The note under a group of closed Tasks about those closed too long ago to show.
struct OlderTasksNote: View {
    let group: TaskGroup
    let result: ViewResult

    var body: some View {
        if let note = olderTasksNote(group, of: result) {
            Text(note)
                .font(TextRole.callout.font)
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
        }
    }
}

extension View {
    /// Lets dragged Tasks be dropped on this part of `group`; a group that takes none does not light up.
    func dropsTasks(on group: TaskGroup, of tracker: TrackerModel, target: Binding<TaskGroup.ID?>) -> some View {
        dropDestination(for: String.self) { items, _ in
            let tasks = items.compactMap(UUID.init(uuidString:))
            guard !tasks.isEmpty, tracker.acceptsDrop(on: group) else { return false }
            _Concurrency.Task { await tracker.drop(tasks, on: group) }
            return true
        } isTargeted: { isTargeted in
            if isTargeted, tracker.acceptsDrop(on: group) {
                target.wrappedValue = group.id
            } else if target.wrappedValue == group.id {
                target.wrappedValue = nil
            }
        }
    }
}

/// The field to write a new Task, in a group or above the view. Return creates the Task and leaves the field open
/// for the next; Escape closes it, and so does clicking elsewhere while it is empty.
struct NewTaskRow: View {
    /// Where to scroll to bring the field into sight; only one is open at a time.
    static let scrollID = "New Task"

    let tracker: TrackerModel
    let group: TaskGroup.ID?
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            TextField(tracker.newTask?.prompt ?? "", text: title)
                .textFieldStyle(.plain)
                .font(TrackerMetrics.current.titleFont.font)
                .focused($isFocused)
                .onSubmit { _Concurrency.Task { await tracker.createTask() } }
                .onExitCommand { tracker.cancelNewTask() }
            if let message = tracker.newTask?.errorMessage {
                Text(message).font(TextRole.callout.font).foregroundStyle(ColorRole.danger.color)
            }
        }
        .padding(.horizontal, Spacing.large)
        .padding(.vertical, Spacing.medium)
        .background(ColorRole.card.color, in: RoundedRectangle(cornerRadius: Radius.control))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.control).strokeBorder(.tint, lineWidth: 1)
        }
        .task {
            // A field in a lazy stack takes the focus only once it is laid out.
            try? await _Concurrency.Task.sleep(for: .milliseconds(50))
            isFocused = true
        }
        .onChange(of: isFocused) {
            // Another `+` may have opened the field elsewhere by now.
            if !isFocused, tracker.newTaskGroup == group, tracker.newTask?.title == "" { tracker.cancelNewTask() }
        }
    }

    private var title: Binding<String> {
        Binding(get: { tracker.newTask?.title ?? "" }, set: { tracker.newTask?.title = $0 })
    }
}

/// What a view without Tasks shows.
struct TrackerEmptyView: View {
    let tracker: TrackerModel
    let hiddenClosedCount: Int

    var body: some View {
        let content = TrackerEmptyContent(
            view: tracker.view, hasFilter: tracker.options.hasFilter, hiddenClosedCount: hiddenClosedCount)
        ContentUnavailableView {
            Label(content.title, systemImage: content.systemImage)
        } description: {
            Text(content.message)
        } actions: {
            Button(AppAction.newTask.title) { tracker.startNewTask() }
        }
        .frame(maxHeight: .infinity)
    }
}
