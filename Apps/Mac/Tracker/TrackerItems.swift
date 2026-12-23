import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// What the rows and cards of a view need besides their Task.
@MainActor
struct TrackerItemContext {
    let actions: TaskActionsModel
    let result: ViewResult
    let days: RelativeDays
    private let items: TaskItemSource

    var tracker: TrackerModel { actions.tracker }

    init(actions: TaskActionsModel, result: ViewResult) {
        self.actions = actions
        self.result = result
        days = RelativeDays(today: result.today, timeZone: .current, locale: .current)
        items = TaskItemSource(
            result, settings: actions.tracker.options.settings, projects: actions.tracker.projects, on: days)
    }

    func content(of task: OrganaiserCore.Task) -> TaskItemContent {
        items.content(of: task)
    }

    func rows(of part: GroupPart) -> [TrackerItemRow] {
        part.tasks.map { TrackerItemRow(id: .init(group: part.id, task: $0.id), task: $0) }
    }

    func header(of group: TaskGroup) -> TrackerGroupHeaderContent {
        TrackerGroupHeaderContent(group, in: result, on: days)
    }

    /// What the `+` of a group or of a part of one does; nil when it takes no new Task.
    func addAction(for part: GroupPart) -> (() -> Void)? {
        tracker.canCreateTask(in: part) ? { actions.startNewTask(in: part) } : nil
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
        ForEach(actions.properties(for: row.task)) { action($0.action) }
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

/// The note under a group about its Tasks closed too long ago to show.
struct OlderTasksNote: View {
    let group: TaskGroup
    let context: TrackerItemContext

    var body: some View {
        let closed = context.tracker.options.closedTasksShown
        if let note = olderTasksNote(group, of: context.result, closed: closed) {
            Text(note)
                .font(TextRole.callout.font)
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
        }
    }
}

extension View {
    /// Lets dragged Tasks be dropped here to get into `part`; one that takes none does not light up.
    func dropsTasks(on part: GroupPart, of tracker: TrackerModel, target: Binding<GroupPart.ID?>) -> some View {
        dropDestination(for: String.self) { items, _ in
            let tasks = items.compactMap(UUID.init(uuidString:))
            guard !tasks.isEmpty, tracker.acceptsDrop(on: part) else { return false }
            _Concurrency.Task { await tracker.drop(tasks, on: part) }
            return true
        } isTargeted: { isTargeted in
            if isTargeted, tracker.acceptsDrop(on: part) {
                target.wrappedValue = part.id
            } else if target.wrappedValue == part.id {
                target.wrappedValue = nil
            }
        }
    }
}

/// What a view without Tasks shows.
struct TrackerEmptyView: View {
    let actions: TaskActionsModel
    let hiddenClosedCount: Int

    var body: some View {
        let tracker = actions.tracker
        let content = TrackerEmptyContent(
            view: tracker.view, hasFilter: tracker.options.hasFilter, hiddenClosedCount: hiddenClosedCount)
        ContentUnavailableView {
            Label(content.title, systemImage: content.systemImage)
        } description: {
            Text(content.message)
        } actions: {
            if tracker.options.hasFilter {
                Button("Remove Filters") { tracker.options.clearFilter() }
            }
            Button(AppAction.newTask.title) { actions.startNewTask() }
        }
        .frame(maxHeight: .infinity)
    }
}
