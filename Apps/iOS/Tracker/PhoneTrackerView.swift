import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The open view of the Tracker on the iPhone: a list, or a board that shows one column at a time.
struct PhoneTrackerView: View {
    let actions: TaskActionsModel
    @State private var showsProjectSettings = false
    @State private var showsLabels = false

    private var tracker: TrackerModel { actions.tracker }

    var body: some View {
        PhoneTrackerSearch(
            actions: actions, keepsField: tracker.place.layout == .board || tracker.showsEmptyState
        ) {
            if let result = tracker.result {
                // An inset, so that the search field in the bar above still belongs to the list.
                shown(result)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .safeAreaInset(edge: .top, spacing: 0) {
                        VStack(spacing: 0) {
                            OpenSprintHeader(tracker: tracker)
                            filterBar
                        }
                    }
            }
            // Without a result yet nothing shows: loading takes a moment, and a spinner would only flicker.
        }
        .background(ColorRole.background.color)
        .safeAreaInset(edge: .top, spacing: 0) {
            PhoneTrackerMessages(actions: actions)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .sheet(item: filterMenu) { menu in FilterSheet(menu) { actions.closeFilterMenu() } }
        .sheet(isPresented: Bindable(actions).isShowingDisplayOptions) { DisplayOptionsSheet(tracker.options) }
        .sheet(isPresented: $showsLabels) {
            LabelEditorView(commands: tracker.commands, projectID: project?.id)
        }
        .sheet(isPresented: $showsProjectSettings) {
            if let project {
                NavigationStack {
                    PhoneProjectSettings(commands: tracker.commands, projectID: project.id)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Done") { showsProjectSettings = false }
                            }
                        }
                }
            }
        }
    }

    private var title: String {
        TrackerSidebarContent.view(
            tracker.view, projects: tracker.projects, epics: tracker.epics, savedViews: tracker.savedViews
        ).title
    }

    private var filterMenu: Binding<FilterMenuModel?> {
        Binding { actions.filterMenu } set: { if $0 == nil { actions.closeFilterMenu() } }
    }

    /// The filter, with Save and Reset for a changed Saved view.
    private var filterBar: some View {
        VStack(spacing: 0) {
            MissingProjectsNotice(tracker: tracker)
            FilterBar(
                tracker.options, menu: actions.filterMenu, open: { actions.openFilterMenu(at: $0) },
                close: { actions.closeFilterMenu() }, showsWithoutFilter: tracker.hasUnsavedViewChanges,
                trailing: { SavedViewChanges(actions: actions).padding(.trailing, Spacing.xLarge) })
            .padding(.bottom, Spacing.xSmall)
        }
        .frame(maxWidth: .infinity)
        .background((tracker.place.layout == .board ? ColorRole.surface : .background).color)
    }

    @ViewBuilder
    private func shown(_ result: ViewResult) -> some View {
        let items = PhoneTrackerItems(actions: actions, result: result)
        if tracker.showsEmptyState {
            emptyState(result)
        } else if tracker.place.layout == .board {
            PhoneTrackerBoard(items: items).id(tracker.place)
        } else {
            PhoneTrackerList(items: items).id(tracker.place)
        }
    }

    private func emptyState(_ result: ViewResult) -> some View {
        let content = TrackerEmptyContent(
            view: tracker.view, sprint: tracker.sprintPhase, hasFilter: tracker.options.hasFilter,
            hiddenClosedCount: result.hiddenClosedCount)
        return ContentUnavailableView {
            Label(content.title, systemImage: content.systemImage)
        } description: {
            Text(content.message)
        } actions: {
            if tracker.options.hasFilter {
                Button("Remove Filters") { tracker.options.clearFilter() }
            }
            if content.offersNewTask {
                Button(AppAction.newTask.title) { actions.startNewTask() }
            }
        }
    }

    /// The Project whose view is open.
    private var project: Project? {
        guard case .project(let id) = tracker.view else { return nil }
        return tracker.projects.first { $0.id == id }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            let isBoard = tracker.place.layout == .board
            Button(
                isBoard ? "Show as List" : "Show as Board",
                systemImage: isBoard ? "list.bullet" : "rectangle.split.3x1"
            ) { tracker.switchLayout() }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button(AppAction.addFilter.title, systemImage: "line.3.horizontal.decrease") { actions.openFilterMenu() }
                .disabled(tracker.search.isSearching)
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu("More", systemImage: "ellipsis") {
                Button("Display Options…", systemImage: "slider.horizontal.3") { actions.toggleDisplayOptions() }
                    .disabled(tracker.search.isSearching)
                PhoneSavedViewActions(actions: actions)
                PhoneEpicLinks(tracker: tracker)
                if project != nil {
                    Button("Project Settings…", systemImage: "gearshape") { showsProjectSettings = true }
                }
                Button("Edit Labels…", systemImage: "tag") { showsLabels = true }
            }
        }
    }
}
