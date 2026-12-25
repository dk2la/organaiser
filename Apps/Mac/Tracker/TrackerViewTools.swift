import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The buttons of the bar that narrow down and arrange the open view.
struct TrackerViewTools: View {
    let actions: TaskActionsModel

    var body: some View {
        IconButton(
            AppAction.addFilter.title, systemImage: "line.3.horizontal.decrease", help: AppAction.addFilter.tooltip
        ) { actions.openFilterMenu() }
            .filterMenu(actions.filterMenu, at: .button) { actions.closeFilterMenu() }
            .disabled(actions.tracker.search.isSearching)
        IconButton(
            AppAction.displayOptions.title, systemImage: "slider.horizontal.3", help: AppAction.displayOptions.tooltip
        ) { actions.toggleDisplayOptions() }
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
