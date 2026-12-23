import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The toolbar buttons that narrow down and arrange the open view.
struct TrackerViewTools: ToolbarContent {
    let actions: TaskActionsModel

    var body: some ToolbarContent {
        ToolbarItem {
            Button(AppAction.addFilter.title, systemImage: "line.3.horizontal.decrease") { actions.openFilterMenu() }
                .help(AppAction.addFilter.tooltip)
                .filterMenu(actions.filterMenu, at: .button) { actions.closeFilterMenu() }
                .disabled(actions.tracker.search.isSearching)
        }
        ToolbarItem {
            Button(AppAction.displayOptions.title, systemImage: "slider.horizontal.3") {
                actions.toggleDisplayOptions()
            }
            .help(AppAction.displayOptions.tooltip)
            .popover(isPresented: Binding {
                actions.isShowingDisplayOptions
            } set: {
                actions.isShowingDisplayOptions = $0
            }, arrowEdge: .bottom) {
                DisplayOptionsMenu(actions.tracker.options)
            }
            .disabled(actions.tracker.search.isSearching)
        }
    }
}

/// The filter bar of the open view, over its Tasks, with Save and Reset for a changed Saved view.
struct TrackerFilterBar: View {
    let actions: TaskActionsModel

    var body: some View {
        FilterBar(
            actions.tracker.options, menu: actions.filterMenu, open: { actions.openFilterMenu(at: $0) },
            close: { actions.closeFilterMenu() }, showsWithoutFilter: actions.tracker.hasUnsavedViewChanges,
            trailing: { SavedViewChanges(actions: actions) })
        .padding(.horizontal, Spacing.large)
        .padding(.vertical, Spacing.medium)
    }
}
