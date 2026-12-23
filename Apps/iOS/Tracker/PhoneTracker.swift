import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The iPhone's Tracker. It opens on Today; one step back is the list of every view and Project. A Task opens over
/// either. Which view and which Task are open lives in the models; `TaskActionsModel` carries out every action.
struct PhoneTracker: View {
    let actions: TaskActionsModel
    /// Whether the user went back to the list of views.
    @State private var showsViews = false

    private var tracker: TrackerModel { actions.tracker }

    /// A screen over the list of views.
    private enum Route: Hashable {
        /// The view that is open in the model.
        case view
        case task(OrganaiserCore.Task.ID)
    }

    var body: some View {
        NavigationStack(path: path) {
            PhoneTrackerViews(actions: actions) { view in
                tracker.open(view)
                showsViews = false
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .view: PhoneTrackerView(actions: actions)
                case .task(let id): PhoneTaskPage(commands: tracker.commands, taskID: id)
                }
            }
        }
        .showsSyncProblem()
        .newTaskDialog(Bindable(actions).newTask)
        .editsSavedView(Bindable(actions).savedViewEditor)
        // Which property of which Task it sets, the model remembers.
        .sheet(item: propertyMenu) { menu in PropertySheet(menu) { actions.choose($0) } }
        .onChange(of: actions.shownGroups) { actions.update() }
    }

    private var path: Binding<[Route]> {
        Binding {
            (showsViews ? [] : [.view]) + (tracker.navigator.openTask.map { [.task($0)] } ?? [])
        } set: { path in
            if case .task? = path.last {} else { tracker.navigator.closeScreens(over: .tracker) }
            if !path.contains(.view), !showsViews {
                showsViews = true
                tracker.search.text = ""
            }
        }
    }

    private var propertyMenu: Binding<PropertyMenuModel?> {
        Binding { actions.menu?.content } set: { if $0 == nil { actions.closeMenu() } }
    }
}

/// Every view of the Tracker and every Project.
struct PhoneTrackerViews: View {
    let actions: TaskActionsModel
    let open: (TrackerViewID) -> Void
    @State private var editing: ProjectSheet?

    private var tracker: TrackerModel { actions.tracker }

    /// The screens to create and edit Projects.
    private enum ProjectSheet: Identifiable {
        case all
        case project(key: String)

        var id: String { if case .project(let key) = self { key } else { "" } }
    }

    var body: some View {
        PhoneTrackerSearch(actions: actions) {
            List {
                Section {
                    row(.today)
                    row(.allTasks)
                    row(.withoutProject)
                    PhoneSavedViewRows(actions: actions, isPinned: true, open: open)
                }
                Section {
                    ForEach(tracker.projects) { project in
                        row(.project(project.id))
                            .contextMenu {
                                Button("Edit Project…", systemImage: "pencil") {
                                    editing = .project(key: project.key)
                                }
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
        .sheet(item: $editing) { sheet in
            NavigationStack {
                Group {
                    switch sheet {
                    case .all: ProjectListView(commands: tracker.commands)
                    case .project(let key): ProjectView(commands: tracker.commands, projectKey: key)
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Done") { editing = nil } }
                }
            }
        }
    }

    private func row(_ view: TrackerViewID) -> some View {
        Button { open(view) } label: {
            TrackerSidebarRow(.view(view, projects: tracker.projects, todayCount: tracker.todayCount))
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
    private let content: Content

    init(actions: TaskActionsModel, @ViewBuilder content: () -> Content) {
        self.actions = actions
        search = actions.tracker.search
        self.content = content()
    }

    var body: some View {
        Group {
            if search.isSearching { results } else { content }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .searchable(text: $search.text, prompt: "Search Tasks or keys")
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
