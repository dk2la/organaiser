import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Tracker's screen on the Mac: the open view as a list or a board, or the Tasks found by the search. Which
/// view is open and where the user is in it lives in `TrackerModel`.
struct TrackerView: View {
    let tracker: TrackerModel
    @Bindable private var search: TaskSearchModel
    @Environment(AppNavigator.self) private var navigator
    @State private var isShowingStatuses = false
    @State private var isGoingToKey = false
    @State private var keyToFind = ""

    init(tracker: TrackerModel) {
        self.tracker = tracker
        search = tracker.search
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(background.color)
            .overlay(alignment: .bottom) { errorBanner }
            .navigationTitle(title)
            .searchable(text: $search.text, prompt: "Search Tasks or keys")
            .task(id: search.text) { await search.search() }
            .task { await search.followUpdates() }
            .toolbar { toolbar }
            .sheet(isPresented: $isShowingStatuses) {
                StatusEditorView(commands: tracker.commands, projectID: project?.id)
            }
            .alert("Go to Key", isPresented: $isGoingToKey) {
                TextField("Task key, e.g. ORG-12", text: $keyToFind).autocorrectionDisabled()
                Button("Open") {
                    let key = keyToFind
                    _Concurrency.Task { await tracker.openTask(withKey: key) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("A Task's current key or any key it had before it moved.")
            }
            .openTask(of: tracker)
            .onAreaRequest(navigator) { navigator in
                if navigator.take(.newTask) {
                    search.text = ""
                    tracker.startNewTask()
                } else if navigator.take(.goToTaskKey) {
                    keyToFind = ""
                    isGoingToKey = true
                }
            }
    }

    @ViewBuilder private var content: some View {
        if search.isSearching {
            TrackerSearchResults(tracker: tracker)
        } else if let result = tracker.result {
            VStack(spacing: 0) {
                if tracker.newTask != nil, tracker.newTaskGroup == nil {
                    NewTaskRow(tracker: tracker, group: nil)
                        .padding(.horizontal, Spacing.medium)
                        .padding(.top, Spacing.medium)
                }
                if tracker.showsEmptyState {
                    TrackerEmptyView(tracker: tracker, hiddenClosedCount: result.hiddenClosedCount)
                } else if tracker.place.layout == .board {
                    TrackerBoard(tracker: tracker, result: result).id(tracker.place)
                } else {
                    TrackerList(tracker: tracker, result: result).id(tracker.place)
                }
            }
        }
        // Without a result yet nothing shows: loading takes a moment, and a spinner would only flicker.
    }

    private var background: ColorRole {
        tracker.place.layout == .board && !search.isSearching ? .surface : .background
    }

    private var title: String { TrackerSidebarContent.view(tracker.view, projects: tracker.projects).title }

    /// The Project whose view is open.
    private var project: Project? {
        guard case .project(let id) = tracker.view else { return nil }
        return tracker.projects.first { $0.id == id }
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
            .help(help(.switchLayout))
        }
        ToolbarItem {
            Button(AppAction.newTask.title, systemImage: "plus") { tracker.startNewTask() }
                .help(help(.newTask))
        }
        ToolbarItem {
            // Today and All Tasks have no Statuses of their own.
            if project != nil || tracker.view == .withoutProject {
                Menu("More", systemImage: "ellipsis") {
                    Button("Edit Statuses…") { isShowingStatuses = true }
                    if let project {
                        NavigationLink("Edit Project…", value: ProjectRoute.project(key: project.key))
                    }
                }
                .menuIndicator(.hidden)
            }
        }
    }

    private func help(_ action: AppAction) -> String {
        ([action.title] + (action.menuKeys.map { ["(\($0))"] } ?? [])).joined(separator: " ")
    }

    @ViewBuilder private var errorBanner: some View {
        if let message = tracker.errorMessage {
            HStack(spacing: Spacing.medium) {
                Text(message).font(TextRole.callout.font).foregroundStyle(ColorRole.danger.color)
                Button("Close", systemImage: "xmark") { tracker.errorMessage = nil }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
            }
            .padding(.horizontal, Spacing.large)
            .padding(.vertical, Spacing.medium)
            .background(ColorRole.card.color, in: RoundedRectangle(cornerRadius: Radius.card))
            .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(ColorRole.trackerBorder.color) }
            .padding(Spacing.large)
        }
    }
}

private extension View {
    /// Shows the Task that is open in `tracker`. The only place that does: #98 puts the Task view here.
    func openTask(of tracker: TrackerModel) -> some View {
        inspector(isPresented: Binding(
            get: { tracker.openTask != nil }, set: { if !$0 { tracker.closeTask() } }
        )) {
            if let task = tracker.openTask {
                TaskDetailView(
                    commands: tracker.commands, taskID: task, presentation: .inspector { tracker.closeTask() }
                )
                .id(task)
                .inspectorColumnWidth(min: 300, ideal: 350, max: 480)
            }
        }
    }
}
