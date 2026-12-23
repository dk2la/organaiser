import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// What the rows and cards of a view need besides their Task.
@MainActor
struct TrackerItemContext {
    let actions: TaskActionsModel
    let result: ViewResult
    let days: RelativeDays

    var tracker: TrackerModel { actions.tracker }

    init(actions: TaskActionsModel, result: ViewResult) {
        self.actions = actions
        self.result = result
        days = RelativeDays(today: result.today, timeZone: .current, locale: .current)
    }

    func content(of task: OrganaiserCore.Task) -> TaskItemContent {
        TaskItemContent(task: task, status: result.status(of: task), in: result.statuses, on: days)
    }

    func rows(of group: TaskGroup) -> [TrackerItemRow] {
        group.tasks.map { TrackerItemRow(id: .init(group: group.id, task: $0.id), task: $0) }
    }

    func header(of group: TaskGroup) -> TrackerGroupHeaderContent {
        TrackerGroupHeaderContent(group, in: result, on: days)
    }

    /// What the `+` of a group does; nil when the group takes no new Task.
    func addAction(for group: TaskGroup) -> (() -> Void)? {
        tracker.canCreateTask(in: group) ? { tracker.startNewTask(in: group) } : nil
    }
}

/// A Task in one of its groups; a Task with two labels is in both of theirs.
struct TrackerItemRow: Identifiable {
    let id: TaskActionsModel.Row
    let task: OrganaiserCore.Task
}

/// A Task as a row of the list or a card of the board, with what both can do: open or be selected by a click, be
/// dragged to another group, the property menu and the right-click menu.
struct TrackerItem: View {
    let row: TaskActionsModel.Row
    let content: TaskItemContent
    let actions: TaskActionsModel
    let layout: ViewLayout
    @State private var isHovered = false
    /// Where the pointer was last seen: rows that scroll under a resting pointer are not highlighted.
    @State private var pointer: CGPoint?

    var body: some View {
        item
            .onContinuousHover(coordinateSpace: .global) { phase in
                switch phase {
                case .active(let location):
                    isHovered = true
                    if let pointer, pointer != location { actions.point(at: row) }
                    pointer = location
                case .ended:
                    isHovered = false
                    pointer = nil
                }
            }
            .onTapGesture { actions.click(row, modifiers: .pressedNow) }
            .draggable(row.task.uuidString) {
                TaskBoardCard(content).frame(width: TrackerBoard.columnWidth)
            }
            .contextMenu { contextMenu }
            .popover(isPresented: showsMenu, attachmentAnchor: menuAnchor, arrowEdge: menuEdge) {
                if let menu = actions.menu {
                    PropertyMenu(menu.content) { actions.choose($0) }
                }
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { actions.click(row) }
    }

    @ViewBuilder private var item: some View {
        switch layout {
        case .list: TaskRow(content, state: state)
        case .board: TaskBoardCard(content, state: state)
        }
    }

    private var state: TrackerItemState {
        var state: TrackerItemState = isHovered ? .hovered : []
        if actions.selection.highlight == row { state.insert(.highlighted) }
        if actions.selection.isSelected(row.task) { state.insert(.selected) }
        return state
    }

    private var showsMenu: Binding<Bool> {
        Binding { actions.menu?.row == row } set: { if !$0, actions.menu?.row == row { actions.closeMenu() } }
    }

    /// In the list under the start of the title: the middle of a wide row is far from what the user looks at.
    private var menuAnchor: PopoverAttachmentAnchor {
        guard layout == .list else { return .rect(.bounds) }
        return .rect(.rect(CGRect(x: 120, y: 0, width: 20, height: TrackerMetrics.current.rowMinHeight)))
    }

    private var menuEdge: Edge { layout == .list ? .bottom : .trailing }

    @ViewBuilder private var contextMenu: some View {
        action(.openTask)
        Divider()
        ForEach(EditableProperty.allCases) { action($0.action) }
        if row.group != TaskActionsModel.searchGroup {
            Divider()
            ForEach([AppAction.moveUp, .moveDown, .moveToTop, .moveToBottom], id: \.self) { action($0) }
        }
        Divider()
        action(.moveToTrash, role: .destructive)
    }

    /// For the selected Tasks when this one is among them, otherwise for this one.
    private func action(_ action: AppAction, role: ButtonRole? = nil) -> some View {
        Button(action.title, role: role) { actions.perform(action, on: row) }
    }
}

private extension Set<KeyCombination.Modifier> {
    /// The keys held down during the click that is being handled.
    @MainActor static var pressedNow: Self {
        let flags = NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
        var modifiers: Self = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        return modifiers
    }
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
