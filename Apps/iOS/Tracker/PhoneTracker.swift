import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The iPhone's Tracker. It opens on Today; one step back is the list of every view and Project. A Task opens over
/// either, and its subtasks and related Tasks over it. Which view and which Task are open lives in the models;
/// `TaskActionsModel` carries out every action.
struct PhoneTracker: View {
    let actions: TaskActionsModel

    private var tracker: TrackerModel { actions.tracker }

    /// A screen over the list of views.
    private enum Route: Hashable {
        /// The view that is open in the model.
        case view
        case task(OrganaiserCore.Task.ID)
        case drafts
        case epics(Project.ID)
        case epic(Epic.ID)

        /// The screen as the navigator keeps it.
        var appRoute: AppRoute? {
            switch self {
            case .view: nil
            case .task(let id): .task(id)
            case .drafts: .drafts
            case .epics(let project): .epics(project)
            case .epic(let id): .epic(id)
            }
        }

        /// nil for a screen that the Tracker does not open.
        init?(_ appRoute: AppRoute) {
            switch appRoute {
            case .task(let id): self = .task(id)
            case .drafts: self = .drafts
            case .epics(let project): self = .epics(project)
            case .epic(let id): self = .epic(id)
            case .projects, .projectSettings, .note: return nil
            }
        }
    }

    var body: some View {
        NavigationStack(path: path) {
            PhoneTrackerViews(actions: actions) { view in
                tracker.open(view)
                tracker.showsViewList = false
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .view: PhoneTrackerView(actions: actions)
                case .task(let id):
                    PhoneTaskPage(commands: tracker.commands, taskID: id, commentDrafts: actions.commentDrafts) {
                        tracker.navigator.open(task: $0)
                    }
                case .drafts:
                    DraftListView(commands: tracker.commands) { actions.open($0) }
                        .contentMargins(.bottom, CaptureButtonStyle.floatingContentClearance, for: .scrollContent)
                        .navigationBarTitleDisplayMode(.inline)
                case .epics(let project): PhoneEpics(actions: actions, projectID: project)
                case .epic(let id): PhoneEpicPage(actions: actions, epicID: id)
                }
            }
        }
        .showsSyncProblem()
        .editsSavedView(Bindable(actions).savedViewEditor)
        // Which property of which Task it sets, the model remembers.
        .sheet(item: propertyMenu) { menu in PropertySheet(menu) { actions.choose($0) } }
        .onChange(of: actions.shownGroups) { actions.update() }
    }

    /// Over the open view or the list of views: the screens the user went to, one over the other.
    private var path: Binding<[Route]> {
        Binding {
            (tracker.showsViewList ? [] : [.view]) + tracker.navigator.path(over: .tracker).compactMap(Route.init)
        } set: { path in
            tracker.navigator.setPath(path.compactMap(\.appRoute), over: .tracker)
            if !path.contains(.view), !tracker.showsViewList {
                tracker.showsViewList = true
                tracker.search.text = ""
            }
        }
    }

    private var propertyMenu: Binding<PropertyMenuModel?> {
        Binding { actions.menu?.content } set: { if $0 == nil { actions.closeMenu() } }
    }
}

/// Every view of the Tracker, the drafts while there are any, and every Project.
struct PhoneTrackerViews: View {
    let actions: TaskActionsModel
    let open: (TrackerViewID) -> Void
    @State private var editing: ProjectSheet?
    @State private var drafts: DraftListModel

    init(actions: TaskActionsModel, open: @escaping (TrackerViewID) -> Void) {
        self.actions = actions
        self.open = open
        _drafts = State(initialValue: DraftListModel(commands: actions.tracker.commands))
    }

    private var tracker: TrackerModel { actions.tracker }

    /// The screens to create Projects and change their settings.
    private enum ProjectSheet: Identifiable {
        case all
        case project(Project.ID)

        var id: Project.ID? { if case .project(let id) = self { id } else { nil } }
    }

    var body: some View {
        PhoneTrackerSearch(actions: actions) {
            List {
                Section {
                    row(.today)
                    row(.allTasks)
                    row(.withoutProject)
                    PhoneSavedViewRows(actions: actions, isPinned: true, open: open)
                    if !drafts.drafts.isEmpty {
                        row(.drafts(count: drafts.drafts.count)) { tracker.navigator.open(.drafts) }
                    }
                }
                Section {
                    ForEach(tracker.projects) { project in
                        row(.project(project.id))
                            .contextMenu {
                                Button("Epics", systemImage: "square.stack.3d.up") {
                                    tracker.navigator.open(.epics(project.id))
                                }
                                Button("Project Settings…", systemImage: "gearshape") {
                                    editing = .project(project.id)
                                }
                            }
                        ForEach(tracker.sprints(of: project.id)) { sprint in
                            row(.sprint(sprint.number, project: project.id), as: .sprint(sprint, in: .current))
                                .padding(.leading, Spacing.large)
                                .accessibilityHint(project.name)
                        }
                        if tracker.hasEpics(project.id) {
                            row(.epics) { tracker.navigator.open(.epics(project.id)) }
                                .padding(.leading, Spacing.large)
                                .accessibilityHint(project.name)
                        }
                    }
                } header: {
                    projectsHeader
                }
                if tracker.savedViews.contains(where: { !$0.isPinned }) {
                    Section {
                        PhoneSavedViewRows(actions: actions, isPinned: false, open: open)
                    } header: {
                        header("Other Saved Views")
                    }
                }
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 0)
            .contentMargins(.bottom, CaptureButtonStyle.floatingContentClearance, for: .scrollContent)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { PhoneTrackerMessages(actions: actions) }
        .navigationTitle("Tracker")
        .task {
            await drafts.refresh()
            await drafts.followUpdates()
        }
        .sheet(item: $editing) { sheet in
            NavigationStack {
                Group {
                    switch sheet {
                    case .all: ProjectListView(commands: tracker.commands)
                    case .project(let id): PhoneProjectSettings(commands: tracker.commands, projectID: id)
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Done") { editing = nil } }
                }
            }
        }
    }

    private func row(_ view: TrackerViewID, as content: TrackerSidebarContent? = nil) -> some View {
        row(content ?? .view(view, projects: tracker.projects, todayCount: tracker.todayCount)) { open(view) }
    }

    private func row(_ content: TrackerSidebarContent, open: @escaping () -> Void) -> some View {
        Button(action: open) {
            TrackerSidebarRow(content)
                .padding(.horizontal, Spacing.medium)
        }
        .buttonStyle(TrackerRowButtonStyle())
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
    }

    private var projectsHeader: some View {
        header("Projects") {
            Button("Create or Edit Projects", systemImage: "plus") { editing = .all }
                .labelStyle(.iconOnly)
                .frame(minWidth: TrackerMetrics.current.minimumTarget, minHeight: TrackerMetrics.current.minimumTarget)
                .contentShape(Rectangle())
        }
    }

    private func header(_ title: String, @ViewBuilder trailing: () -> some View = { EmptyView() }) -> some View {
        HStack {
            Text(title)
                .font(TrackerMetrics.current.headerFont.font)
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            trailing()
        }
        .frame(minHeight: TrackerMetrics.current.minimumTarget)
        .padding(.leading, Spacing.xLarge)
        .padding(.trailing, Spacing.medium)
        .background(ColorRole.background.color)
        .listRowInsets(EdgeInsets())
    }
}

/// Adds the search field of the Tracker to a screen. While there is something to search for, the Tasks found take
/// the place of its content.
struct PhoneTrackerSearch<Content: View>: View {
    private let actions: TaskActionsModel
    @Bindable private var search: TaskSearchModel
    private let keepsField: Bool
    private let content: Content

    /// - Parameter keepsField: the field always shows. Needed where no list can be pulled down to bring it out: beside
    ///   what scrolls sideways, such as a board, iOS hides it for good.
    init(actions: TaskActionsModel, keepsField: Bool = false, @ViewBuilder content: () -> Content) {
        self.actions = actions
        self.keepsField = keepsField
        search = actions.tracker.search
        self.content = content()
    }

    var body: some View {
        Group {
            if search.isSearching { results } else { content }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .searchable(
            text: $search.text, placement: .navigationBarDrawer(displayMode: keepsField ? .always : .automatic),
            prompt: "Search Tasks or keys")
        .task(id: search.text) { await search.search() }
        .task { await search.followUpdates() }
    }

    @ViewBuilder private var results: some View {
        if let message = search.errorMessage {
            Text(message).foregroundStyle(ColorRole.danger.color).padding(Spacing.xLarge)
        } else if search.results.isEmpty {
            ContentUnavailableView.search(text: search.text)
        } else {
            let days = RelativeDays.current()
            List {
                Section {
                    ForEach(search.results) { result in
                        let row = TaskActionsModel.Row(group: TaskActionsModel.searchGroup, task: result.id)
                        Button { actions.perform(.openTask, on: row) } label: {
                            TaskRow(content(of: result, on: days))
                        }
                            .buttonStyle(TrackerRowButtonStyle())
                            .contextMenu { PhoneTaskActions(row: row, key: result.task.key, actions: actions) }
                            .listRowInsets(EdgeInsets())
                            .listRowSeparatorTint(ColorRole.separatorSecondary.color)
                    }
                }
                .listSectionSeparator(.hidden)
            }
            .listStyle(.plain)
            .contentMargins(.bottom, CaptureButtonStyle.floatingContentClearance, for: .scrollContent)
        }
    }

    private func content(of result: TaskSearchResult, on days: RelativeDays) -> TaskItemContent {
        // The Status is the only one known here, so a Started one shows half full.
        var content = TaskItemContent(task: result.task, status: result.status, in: [result.status], on: days)
        content.add(.earlierKeys(result.task.aliases ?? []))
        return content
    }
}
