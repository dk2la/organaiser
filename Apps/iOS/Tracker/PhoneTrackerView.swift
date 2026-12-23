import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The open view of the Tracker on the iPhone: a list, or a board that shows one column at a time.
struct PhoneTrackerView: View {
    let actions: TaskActionsModel
    @State private var isEditingProject = false

    private var tracker: TrackerModel { actions.tracker }

    var body: some View {
        PhoneTrackerSearch(actions: actions) {
            if let result = tracker.result { shown(result) }
            // Without a result yet nothing shows: loading takes a moment, and a spinner would only flicker.
        }
        .background(ColorRole.background.color)
        .safeAreaInset(edge: .top, spacing: 0) { errorBanner }
        .navigationTitle(TrackerSidebarContent.view(tracker.view, projects: tracker.projects).title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .sheet(isPresented: $isEditingProject) {
            if let project {
                NavigationStack {
                    ProjectView(commands: tracker.commands, projectKey: project.key)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button("Done") { isEditingProject = false } }
                        }
                }
            }
        }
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
            view: tracker.view, hasFilter: tracker.options.hasFilter, hiddenClosedCount: result.hiddenClosedCount)
        return ContentUnavailableView {
            Label(content.title, systemImage: content.systemImage)
        } description: {
            Text(content.message)
        } actions: {
            Button(AppAction.newTask.title) { tracker.startNewTaskOnPhone() }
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
        if project != nil {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("More", systemImage: "ellipsis") {
                    Button("Edit Project…", systemImage: "pencil") { isEditingProject = true }
                }
            }
        }
    }

    @ViewBuilder private var errorBanner: some View {
        if let message = tracker.errorMessage {
            HStack(spacing: Spacing.medium) {
                Text(message)
                    .font(TextRole.callout.font)
                    .foregroundStyle(ColorRole.danger.color)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Close", systemImage: "xmark") { tracker.errorMessage = nil }
                    .labelStyle(.iconOnly)
                    .frame(
                        minWidth: TrackerMetrics.current.minimumTarget, minHeight: TrackerMetrics.current.minimumTarget)
            }
            .padding(.leading, Spacing.xLarge)
            .padding(.trailing, Spacing.xSmall)
            .background(ColorRole.trackerGroupHeader.color)
        }
    }
}

extension TrackerModel {
    /// The iPhone's button for a new Task. On a board the Task goes into the column on the screen, if it can.
    func startNewTaskOnPhone() {
        let column = groups.first { $0.id == shownColumn }
        startNewTask(in: place.layout == .board ? column.flatMap { canCreateTask(in: $0) ? $0 : nil } : nil)
    }
}
