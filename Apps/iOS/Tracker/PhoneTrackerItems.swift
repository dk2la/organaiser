import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// What the rows and cards of a view need besides their Task.
@MainActor
struct PhoneTrackerItems {
    let actions: TaskActionsModel
    let result: ViewResult
    private let days: RelativeDays
    private let items: TaskItemSource

    var tracker: TrackerModel { actions.tracker }

    init(actions: TaskActionsModel, result: ViewResult) {
        self.actions = actions
        self.result = result
        days = RelativeDays(today: result.today, timeZone: .current, locale: .current)
        items = TaskItemSource(
            result, of: actions.tracker.view, settings: actions.tracker.options.settings,
            projects: actions.tracker.projects, on: days)
    }

    func content(of task: OrganaiserCore.Task) -> TaskItemContent {
        items.content(of: task)
    }

    func header(of group: TaskGroup) -> TrackerGroupHeaderContent {
        TrackerGroupHeaderContent(group, in: result, on: days)
    }

    /// What dragging rows of `part` does; nil where the order cannot be changed.
    func onMove(in part: GroupPart) -> ((IndexSet, Int) -> Void)? {
        actions.canReorder ? { actions.moveRows($0, to: $1, in: part) } : nil
    }

    /// What the `+` of a group or of a part of one does; nil when it takes no new Task.
    func addAction(for part: GroupPart) -> (() -> Void)? {
        tracker.canCreateTask(in: part) ? { actions.startNewTask(in: part) } : nil
    }

    func isClosed(_ task: OrganaiserCore.Task) -> Bool {
        result.status(of: task)?.category.isClosed ?? false
    }
}

/// A Task as a row of the list or a card of the board: a tap opens it, a long press shows its actions.
struct PhoneTrackerItem: View {
    let task: OrganaiserCore.Task
    let row: TaskActionsModel.Row
    let items: PhoneTrackerItems
    let layout: ViewLayout

    var body: some View {
        switch layout {
        case .list:
            button { TaskRow(items.content(of: task)) }
                .buttonStyle(TrackerRowButtonStyle())
        case .board:
            button { TaskBoardCard(items.content(of: task)) }
                .buttonStyle(PressedCardStyle())
        }
    }

    private func button(label: () -> some View) -> some View {
        Button { items.actions.perform(.openTask, on: row) } label: { label() }
            .contextMenu { PhoneTaskActions(row: row, key: task.key, actions: items.actions) }
    }
}

private struct PressedCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// The menu of a long press: `TaskActionsModel.touchActions(on:)`, the list of the Mac's right-click menu, and
/// copying the Task key. A property opens its sheet.
struct PhoneTaskActions: View {
    let row: TaskActionsModel.Row
    let key: TaskKey
    let actions: TaskActionsModel

    var body: some View {
        ForEach(actions.touchActions(on: row), id: \.self) { section in
            if section.contains(.moveToTrash) { copyKey }
            if section.contains(.moveUp) || section.contains(.moveDown) {
                Menu("Reorder", systemImage: "arrow.up.arrow.down") { buttons(section) }
            } else if section.first?.group == .connections {
                Menu(ActionGroup.connections.title, systemImage: "arrow.turn.down.right") { buttons(section) }
            } else {
                Section { buttons(section) }
            }
        }
    }

    private var copyKey: some View {
        Section {
            Button("Copy Task Key", systemImage: "doc.on.doc") { UIPasteboard.general.string = key.description }
        }
    }

    private func buttons(_ section: [AppAction]) -> some View {
        ForEach(section, id: \.self) { action in
            Button(role: action == .moveToTrash ? .destructive : nil) { actions.perform(action, on: row) } label: {
                Label(action.title, systemImage: symbol(of: action))
            }
        }
    }

    /// A system menu shows only SF Symbols, not the app's own icons of Status and Priority.
    private func symbol(of action: AppAction) -> String {
        switch TaskPropertyIcon(action) {
        case .symbol(let name): name
        case .priority: "cellularbars"
        case .status, .labels, .progress: "circle.dashed"
        }
    }
}

/// The header of a part of a group, which scrolls with its rows.
struct PhonePartHeader: View {
    let part: GroupPart
    let items: PhoneTrackerItems

    var body: some View {
        if let subgroup = part.subgroup {
            TrackerGroupHeader(items.header(of: subgroup), placement: .part, onAdd: items.addAction(for: part))
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
    }
}

/// The note under a group of closed Tasks about those closed too long ago to show.
struct PhoneOlderTasksNote: View {
    let group: TaskGroup
    let items: PhoneTrackerItems

    var body: some View {
        let closed = items.tracker.options.closedTasksShown
        if let note = olderTasksNote(group, of: items.result, closed: closed) {
            Text(note)
                .font(TextRole.footnote.font)
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
                .padding(.horizontal, Spacing.xLarge)
                .padding(.vertical, Spacing.large)
        }
    }
}
