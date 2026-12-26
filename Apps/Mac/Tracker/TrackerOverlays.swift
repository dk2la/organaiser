import OrganaiserCore
import OrganaiserDesign
import SwiftUI

extension View {
    /// Tells `actions` which Tasks are on the screen.
    func followsShownTasks(_ actions: TaskActionsModel) -> some View {
        modifier(ShownTasksFollower(actions: actions))
    }

    /// Shows the highlighted Task over the view while the user peeks at it.
    func peeks(with actions: TaskActionsModel) -> some View {
        modifier(TaskPeek(actions: actions))
    }
}

/// On its own so that only this is evaluated again with every change of the Tasks.
private struct ShownTasksFollower: ViewModifier {
    let actions: TaskActionsModel

    func body(content: Content) -> some View {
        content
            .onChange(of: actions.shownGroups, initial: true) { actions.update() }
            .onChange(of: actions.tracker.place) { actions.update() }
    }
}

/// The Task's page as a card on the right; the list stays in sight, so the arrow keys can go on through it.
private struct TaskPeek: ViewModifier {
    let actions: TaskActionsModel
    @Environment(AppNavigator.self) private var navigator

    func body(content: Content) -> some View {
        content.overlay(alignment: .trailing) {
            if let task = actions.peekedTask {
                let shape = RoundedRectangle(cornerRadius: Radius.large)
                TaskPageView(
                    commands: actions.tracker.commands, taskID: task,
                    presentation: .peek(
                        close: { actions.stopPeeking() }, open: { actions.perform(.openTask) }),
                    commentDrafts: actions.commentDrafts, openNote: { navigator.open(note: $0) }
                )
                .id(task)
                .frame(maxWidth: TaskPageMetrics.peekWidth)
                .clipShape(shape)
                .overlay { shape.strokeBorder(ColorRole.trackerBorder.color) }
                .compositingGroup()
                .shadow(radius: TaskPageMetrics.peekShadow)
                .padding(Spacing.large)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(AppAction.peek.title)
            }
        }
    }
}
