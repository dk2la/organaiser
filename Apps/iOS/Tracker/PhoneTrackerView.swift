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
        PhoneTrackerSearch(actions: actions) {
            if let result = tracker.result {
                // An inset, so that the list still reaches the navigation bar and moves its search field away.
                shown(result)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .safeAreaInset(edge: .top, spacing: 0) { OpenSprintHeader(tracker: tracker) }
            }
            // Without a result yet nothing shows: loading takes a moment, and a spinner would only flicker.
        }
        .background(ColorRole.background.color)
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                PhoneTrackerMessages(actions: actions)
                if !tracker.search.isSearching {
                    MissingProjectsNotice(tracker: tracker)
                    SavedViewChanges(actions: actions)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.horizontal, Spacing.xLarge)
                        .padding(.bottom, tracker.hasUnsavedViewChanges ? Spacing.medium : 0)
                }
            }
            .background((tracker.place.layout == .board ? ColorRole.surface : .background).color)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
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
            Menu("More", systemImage: "ellipsis") {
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
