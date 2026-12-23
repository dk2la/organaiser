import OrganaiserCore
import SwiftUI

/// The right-click menu of a Task: what the command palette offers for it too. On its own so that it is put together
/// only when it opens.
struct TaskContextMenu: View {
    let actions: TaskActionsModel
    let row: TaskActionsModel.Row

    var body: some View {
        let groups = actions.taskActions(on: row)
        ForEach(groups, id: \.self) { group in
            if group.first?.group == .connections {
                Menu(ActionGroup.connections.title) { items(group) }
            } else {
                items(group)
            }
            if group != groups.last { Divider() }
        }
    }

    private func items(_ group: [AppAction]) -> some View {
        ForEach(group, id: \.self) { action in
            ActionMenuItem(action: action, role: action == .moveToTrash ? .destructive : nil) {
                actions.perform(action, on: row)
            }
        }
    }
}

/// The Task menu of the menu bar: the actions for the open, the selected or the highlighted Tasks. It does not follow
/// the highlight: an action without a Task does nothing.
struct TaskCommands: Commands {
    let actions: TaskActionsModel
    @FocusedValue(\.appNavigator) private var navigator

    var body: some Commands {
        CommandMenu("Task") {
            items(of: .task)
            Divider()
            items(of: .connections)
            Divider()
            items(of: .order)
        }
    }

    private func items(of group: ActionGroup) -> some View {
        ForEach(group.actions, id: \.self) { action in
            ActionMenuItem(action: action) { actions.perform(action) }
                .disabled(navigator == nil || !actions.isForHere(action))
        }
    }
}

/// A menu item that shows the keys of its action without taking them. As a real key equivalent AppKit would run it
/// also while text is typed; the keys reach the action through `TaskActionsModel.press`.
struct ActionMenuItem: View {
    let action: AppAction
    /// Instead of the title of the action.
    var title: String?
    var role: ButtonRole?
    let perform: () -> Void

    var body: some View {
        Button(title ?? action.title, role: role, action: perform)
            .badge(action.readableKeys.first.map { Text($0) })
    }
}
