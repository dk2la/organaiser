import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Tracker's screen on the Mac: the open view as a list or a board, or the Tasks found by the search. Which
/// view is open and where the user is in it lives in `TrackerModel`.
struct TrackerView: View {
    private let actions: TaskActionsModel
    private let tracker: TrackerModel
    @Bindable private var search: TaskSearchModel
    @Environment(AppNavigator.self) private var navigator
    @State private var isShowingStatuses = false
    @State private var isShowingLabels = false
    @FocusState private var isSearchFocused: Bool

    init(actions: TaskActionsModel) {
        self.actions = actions
        tracker = actions.tracker
        search = tracker.search
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(background.color)
            .followsShownTasks(actions)
            .peeks(with: actions)
            .showsTrackerMessages(of: actions)
            .navigationTitle(title)
            .navigationSubtitle(subtitle)
            .searchable(text: $search.text, prompt: "Search Tasks or keys")
            .searchFocused($isSearchFocused)
            .onSubmit(of: .search) {
                isSearchFocused = false
                actions.enterSearchResults()
            }
            .task(id: search.text) { await search.search() }
            .task { await search.followUpdates() }
            .toolbar { toolbar }
            .sheet(isPresented: $isShowingStatuses) {
                StatusEditorView(commands: tracker.commands, projectID: nil)
            }
            .sheet(isPresented: $isShowingLabels) {
                LabelEditorView(commands: tracker.commands, projectID: project?.id)
            }
            .onAreaRequest(navigator) { navigator in
                if navigator.take(.searchTasks) {
                    isSearchFocused = true
                }
            }
    }

    @ViewBuilder private var content: some View {
        if search.isSearching {
            TrackerSearchResults(actions: actions)
        } else if let result = tracker.result {
            VStack(spacing: 0) {
                OpenSprintHeader(tracker: tracker)
                TrackerFilterBar(actions: actions)
                MissingProjectsNotice(tracker: tracker)
                if tracker.showsEmptyState {
                    TrackerEmptyView(actions: actions, hiddenClosedCount: result.hiddenClosedCount)
                } else if tracker.place.layout == .board, let lanes = tracker.lanes {
                    TrackerLaneBoard(actions: actions, result: result, lanes: lanes).id(tracker.place)
                } else if tracker.place.layout == .board {
                    TrackerBoard(actions: actions, result: result).id(tracker.place)
                } else {
                    TrackerList(actions: actions, result: result).id(tracker.place)
                }
            }
        }
        // Without a result yet nothing shows: loading takes a moment, and a spinner would only flicker.
    }

    private var background: ColorRole {
        tracker.place.layout == .board && !search.isSearching ? .surface : .background
    }

    private var title: String {
        TrackerSidebarContent.view(
            tracker.view, projects: tracker.projects, epics: tracker.epics, savedViews: tracker.savedViews
        ).title
    }

    /// Whose sprint is open, and its days.
    private var subtitle: String {
        guard case .sprint = tracker.view else { return "" }
        return [project?.name, tracker.openSprint?.dates(in: .current)].compactMap(\.self).joined(separator: ", ")
    }

    /// The Project whose view, or one of whose sprints, is open.
    private var project: Project? {
        switch tracker.view {
        case .project(let id), .sprint(_, let id): tracker.projects.first { $0.id == id }
        default: nil
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem {
            Picker("Layout", selection: Binding(
                get: { tracker.place.layout }, set: { tracker.options.setLayout($0) }
            )) {
                Label("List", systemImage: "list.bullet").tag(ViewLayout.list)
                    .accessibilityLabel("List")
                Label("Board", systemImage: "rectangle.split.3x1").tag(ViewLayout.board)
                    .accessibilityLabel("Board")
            }
            .pickerStyle(.segmented)
            .help(AppAction.switchLayout.tooltip)
        }
        TrackerViewTools(actions: actions)
        ToolbarItem {
            Button(AppAction.newTask.title, systemImage: "plus") { actions.startNewTask() }
                .help(AppAction.newTask.tooltip)
        }
        ToolbarItem {
            Menu("More", systemImage: "ellipsis") {
                OpenViewMenuItems(actions: actions)
                // Today, All Tasks and Saved views have no Statuses of their own.
                if let project {
                    Divider()
                    Button("Epics") { navigator.open(.epics(project.id)) }
                    Button("Project Settings…") { navigator.open(.projectSettings(project.id)) }
                } else if case .epic(let id, _) = tracker.view {
                    Divider()
                    Button("Epic Page") { navigator.open(.epic(id)) }
                } else if tracker.view == .withoutProject {
                    Divider()
                    Button("Edit Statuses…") { isShowingStatuses = true }
                }
                Divider()
                Button("Edit Labels…") { isShowingLabels = true }
            }
            .menuIndicator(.hidden)
        }
    }
}
