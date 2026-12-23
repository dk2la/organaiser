import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// What the rows and cards of a view need besides their Task.
@MainActor
struct PhoneTrackerItems {
    let tracker: TrackerModel
    let result: ViewResult
    /// Opens the sheet for a property of a Task.
    let edit: (OrganaiserCore.Task, EditableProperty) -> Void
    private let days: RelativeDays

    init(
        tracker: TrackerModel, result: ViewResult, edit: @escaping (OrganaiserCore.Task, EditableProperty) -> Void
    ) {
        self.tracker = tracker
        self.result = result
        self.edit = edit
        days = RelativeDays(today: result.today, timeZone: .current, locale: .current)
    }

    func content(of task: OrganaiserCore.Task) -> TaskItemContent {
        TaskItemContent(task: task, status: result.status(of: task), in: result.statuses, on: days)
    }

    func header(of group: TaskGroup) -> TrackerGroupHeaderContent {
        TrackerGroupHeaderContent(group, in: result, on: days)
    }

    func isClosed(_ task: OrganaiserCore.Task) -> Bool {
        result.status(of: task)?.category.isClosed ?? false
    }
}

/// A Task as a row of the list or a card of the board: a tap opens it, a long press shows its actions.
struct PhoneTrackerItem: View {
    let task: OrganaiserCore.Task
    let group: TaskGroup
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
        Button { items.tracker.navigator.open(task: task.id) } label: { label() }
            .contextMenu { PhoneTaskActions(task: task, group: group, items: items) }
    }
}

private struct PressedCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// The menu of a long press: `TrackerModel.actions(for:in:)`, the same list as the Mac's right-click menu. A
/// property with a few values shows them in a submenu, a day opens its sheet.
private struct PhoneTaskActions: View {
    let task: OrganaiserCore.Task
    let group: TaskGroup
    let items: PhoneTrackerItems

    private var tracker: TrackerModel { items.tracker }

    var body: some View {
        ForEach(tracker.actions(for: task, in: group), id: \.self) { section in
            if section.contains(where: { if case .reorder = $0 { true } else { false } }) {
                Menu("Reorder", systemImage: "arrow.up.arrow.down") { buttons(section) }
            } else {
                Section { buttons(section) }
            }
        }
    }

    private func buttons(_ actions: [TaskAction]) -> some View {
        ForEach(actions, id: \.self) { action in
            if case .set(let property) = action {
                setter(property, action)
            } else {
                Button(
                    action.title, systemImage: action.systemImage, role: action == .moveToTrash ? .destructive : nil
                ) { perform(action) }
            }
        }
    }

    @ViewBuilder
    private func setter(_ property: EditableProperty, _ action: TaskAction) -> some View {
        let menu = tracker.propertyMenu(property, of: task)
        if menu.isDate || menu.offersSearch {
            Button(action.title, systemImage: action.systemImage) { items.edit(task, property) }
        } else {
            Menu(property.name, systemImage: action.systemImage) {
                ForEach(menu.entries) { entry in
                    // A toggle is how a menu shows a checkmark.
                    Toggle(entry.name, isOn: Binding { entry.isCurrent } set: { _ in
                        _Concurrency.Task { await tracker.set(property, to: entry.choice, on: [task.id]) }
                    })
                }
            }
        }
    }

    private func perform(_ action: TaskAction) {
        switch action {
        case .open: tracker.navigator.open(task: task.id)
        case .set(let property): items.edit(task, property)
        case .reorder(let step): _Concurrency.Task { await tracker.reorder(task, step, in: group) }
        case .copyKey: UIPasteboard.general.string = task.key.description
        case .moveToTrash: _Concurrency.Task { await tracker.moveToTrash(task.id) }
        }
    }
}

/// The note under a group of closed Tasks about those closed too long ago to show.
struct PhoneOlderTasksNote: View {
    let group: TaskGroup
    let result: ViewResult

    var body: some View {
        if let note = olderTasksNote(group, of: result) {
            Text(note)
                .font(TextRole.footnote.font)
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
                .padding(.horizontal, Spacing.xLarge)
                .padding(.vertical, Spacing.large)
        }
    }
}
