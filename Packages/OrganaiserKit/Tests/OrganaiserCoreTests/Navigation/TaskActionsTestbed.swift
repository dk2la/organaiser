import Foundation
@testable import OrganaiserCore
import Testing

/// The Tracker's list or board with its actions, driven the way the Mac window drives it.
@MainActor
struct TaskActionsTestbed {
    let bed: ViewTestbed
    let tracker: TrackerModel
    let actions: TaskActionsModel

    init(records: [TrackerRecord] = [], quickEntry: QuickEntryTools = QuickEntryTools()) {
        bed = ViewTestbed(records: records)
        tracker = TrackerModel(commands: bed.commands)
        actions = TaskActionsModel(tracker: tracker, quickEntry: quickEntry)
    }

    var navigator: AppNavigator { tracker.navigator }

    func open(_ view: TrackerViewID, as layout: ViewLayout = .list) async {
        tracker.open(view)
        if tracker.place.layout != layout { tracker.switchLayout() }
        await tracker.refresh()
        actions.update()
    }

    /// Presses keys one after the other, waits until all is done, and returns whether the last one was taken.
    @discardableResult
    func press(_ keys: PressedKey...) async -> Bool {
        var handled = false
        for key in keys { handled = actions.press(key, at: 0) }
        await actions.settle()
        return handled
    }

    func row(_ title: String) throws -> TaskActionsModel.Row {
        for group in tracker.groups {
            if let task = group.allTasks.first(where: { $0.title == title }) {
                return TaskActionsModel.Row(group: group.id, task: task.id)
            }
        }
        throw CommandError.notFound(title)
    }

    func select(_ titles: String...) throws {
        for title in titles { actions.click(try row(title), modifiers: [.command]) }
    }

    /// Chooses an entry of the open menu by its name.
    func choose(_ name: String) async throws {
        let content = try #require(actions.menu?.content)
        await content.settle()
        actions.choose(try #require(content.entries.first { $0.name == name }).choice)
        await actions.settle()
    }

    var highlighted: String? { actions.selection.highlight.flatMap { actions.task($0.task)?.title } }
    var selected: [String] {
        actions.selection.hasSelection ? actions.selection.target.compactMap { actions.task($0)?.title } : []
    }

    /// The names of the user's commands, newest first.
    func log() async throws -> [String] {
        try await bed.commands.execute(ListActivityLog(), as: .user).map(\.commandName)
    }
}
