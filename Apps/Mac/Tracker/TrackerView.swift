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
    /// The field shows from the key for it until it is left empty, so that the bar stays quiet and nothing takes the
    /// other keys.
    @State private var showsSearch = false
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
            .screenBar(title, subtitle: subtitle) { tools }
            .task(id: search.text) { await search.search() }
            .task { await search.followUpdates() }
            .sheet(isPresented: $isShowingStatuses) {
                StatusEditorView(commands: tracker.commands, projectID: nil)
            }
            .sheet(isPresented: $isShowingLabels) {
                LabelEditorView(commands: tracker.commands, projectID: project?.id)
            }
            .onAreaRequest(navigator) { navigator in
                if navigator.take(.searchTasks) {
                    showsSearch = true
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

    private var searchField: some View {
        TextField("Search Tasks", text: $search.text, prompt: .prompt("Search Tasks or keys"))
            .textFieldStyle(.plain)
            .font(ControlFont.small)
            .focused($isSearchFocused)
            .onAppear { isSearchFocused = true }
            .onChange(of: isSearchFocused) {
                if !isSearchFocused { showsSearch = false }
            }
            .onSubmit {
                isSearchFocused = false
                actions.enterSearchResults()
            }
            .padding(.horizontal, Spacing.medium)
            .frame(width: 190, height: 26)
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(ColorRole.separator.color) }
    }

    @ViewBuilder private var tools: some View {
        if showsSearch || !search.text.isEmpty { searchField }
        IconButton(
            AppAction.switchLayout.title,
            systemImage: tracker.place.layout == .board ? "list.bullet" : "rectangle.split.3x1",
            help: AppAction.switchLayout.tooltip
        ) { actions.perform(.switchLayout) }
        TrackerViewTools(actions: actions)
        ActionsMenu("More") {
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
    }
}
