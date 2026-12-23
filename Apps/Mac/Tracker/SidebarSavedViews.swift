import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The pinned Saved views in the sidebar, in the user's order. A dragged one takes the place of the one it is dropped
/// on; the right-click menu moves them too.
struct PinnedViews: View {
    let navigator: AppNavigator
    let tracker: TrackerModel
    @Environment(TaskActionsModel.self) private var actions
    /// The view that is being dragged.
    @State private var dragged: SavedView.ID?
    /// The view under the dragged one.
    @State private var target: SavedView.ID?

    var body: some View {
        ForEach(tracker.pinnedViews) { view in
            PinnedViewRow(
                view: view, isSelected: navigator.selectedArea == .tracker && tracker.view == .saved(view.id)
            ) {
                tracker.open(.saved(view.id))
                navigator.show(.tracker)
            }
            .contextMenu { SavedViewMenuItems(actions: actions, view: view.id) }
            .overlay(alignment: isBelow(view) ? .bottom : .top) {
                if isTarget(view) { PinnedViewDropLine() }
            }
            .onDrag {
                dragged = view.id
                // Not a bare id: that would be a Task for the groups of the list and the board.
                return NSItemProvider(object: "\(Self.dragPrefix)\(view.id)" as NSString)
            }
            .dropDestination(for: String.self) { items, _ in
                (dragged, target) = (nil, nil)
                guard let id = items.lazy.compactMap(Self.view).first else { return false }
                return actions.dropSavedView(id, on: view.id)
            } isTargeted: { isTargeted in
                if isTargeted { target = view.id } else if target == view.id { target = nil }
            }
        }
    }

    private static let dragPrefix = "saved-view:"

    private static func view(_ item: String) -> SavedView.ID? {
        item.hasPrefix(dragPrefix) ? UUID(uuidString: String(item.dropFirst(dragPrefix.count))) : nil
    }

    private func isTarget(_ view: SavedView) -> Bool { target == view.id && dragged != nil && dragged != view.id }

    private func isBelow(_ view: SavedView) -> Bool { dragged.map { actions.dropsBelow($0, on: view.id) } ?? false }
}

/// Where the dragged view will go. Plainer than the `DropLine` of Tasks: a row of the sidebar leaves no room for its knob.
private struct PinnedViewDropLine: View {
    var body: some View {
        Capsule().fill(.tint).frame(height: 2).allowsHitTesting(false)
    }
}

private struct PinnedViewRow: View {
    let view: SavedView
    let isSelected: Bool
    let open: () -> Void
    @State private var isHovered = false

    var body: some View {
        TrackerSidebarRow(.savedView(view), state: isSelected ? .selected : isHovered ? .hovered : [])
            .onHover { isHovered = $0 }
            // Not a button: that would keep the mouse to itself, and the row could not be dragged.
            .onTapGesture(perform: open)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, open)
    }
}

/// The Saved views that are not pinned, behind a button beside the title of the Tracker; none, no button.
struct UnpinnedViewsMenu: View {
    let navigator: AppNavigator
    let tracker: TrackerModel

    var body: some View {
        let views = tracker.savedViews.filter { !$0.isPinned }
        if !views.isEmpty {
            Menu("Other Saved Views", systemImage: "ellipsis") {
                ForEach(views) { view in
                    Button(view.name, systemImage: view.icon.systemImage) {
                        tracker.open(.saved(view.id))
                        navigator.show(.tracker)
                    }
                }
            }
            .labelStyle(.iconOnly)
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Saved views that are not in the sidebar")
        }
    }
}

/// The right-click menu of a Saved view in the sidebar.
struct SavedViewMenuItems: View {
    let actions: TaskActionsModel
    let view: SavedView.ID

    var body: some View {
        ActionMenuGroups(
            groups: actions.savedViewActions(for: view), title: { actions.title(of: $0, savedView: view) },
            perform: { actions.perform($0, onSavedView: view) })
    }
}

/// What can be done with the open view, for the menu of its screen.
struct OpenViewMenuItems: View {
    let actions: TaskActionsModel

    var body: some View {
        ActionMenuGroups(
            groups: actions.openViewActions, title: { actions.title(of: $0) }, perform: { actions.perform($0) })
    }
}

private struct ActionMenuGroups: View {
    let groups: [[AppAction]]
    let title: (AppAction) -> String
    let perform: (AppAction) -> Void

    var body: some View {
        ForEach(groups, id: \.self) { group in
            ForEach(group, id: \.self) { action in
                ActionMenuItem(
                    action: action, title: title(action), role: action == .deleteView ? .destructive : nil
                ) { perform(action) }
            }
            if group != groups.last { Divider() }
        }
    }
}
