import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The open view of the Tracker on the iPhone: a list, or a board that shows one column at a time.
struct PhoneTrackerView: View {
    let actions: TaskActionsModel
    @State private var showsProjectSettings = false

    private var tracker: TrackerModel { actions.tracker }

    var body: some View {
        PhoneTrackerSearch(actions: actions) {
            if let result = tracker.result {
                // An inset, so that the search field in the bar above still belongs to the list.
                shown(result).safeAreaInset(edge: .top, spacing: 0) { filterBar }
            }
            // Without a result yet nothing shows: loading takes a moment, and a spinner would only flicker.
        }
        .background(ColorRole.background.color)
        .safeAreaInset(edge: .top, spacing: 0) { messages }
        .navigationTitle(TrackerSidebarContent.view(tracker.view, projects: tracker.projects).title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .sheet(item: filterMenu) { menu in FilterSheet(menu) { actions.closeFilterMenu() } }
        .sheet(isPresented: Bindable(actions).isShowingDisplayOptions) { DisplayOptionsSheet(tracker.options) }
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

    private var filterMenu: Binding<FilterMenuModel?> {
        Binding { actions.filterMenu } set: { if $0 == nil { actions.closeFilterMenu() } }
    }

    private var filterBar: some View {
        FilterBar(tracker.options, menu: actions.filterMenu) { step in
            actions.openFilterMenu(at: step)
        } close: {
            actions.closeFilterMenu()
        }
        .padding(.bottom, Spacing.xSmall)
        .background(ColorRole.background.color)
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
            if tracker.options.hasFilter {
                Button("Remove Filters") { tracker.options.clearFilter() }
            }
            Button(AppAction.newTask.title) { actions.startNewTask() }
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
                if project != nil {
                    Button("Project Settings…", systemImage: "gearshape") { showsProjectSettings = true }
                }
            }
        }
    }

    /// Errors, and why an action did nothing; the latter goes away by itself.
    @ViewBuilder private var messages: some View {
        if let message = tracker.errorMessage {
            banner(message, color: .danger) { tracker.errorMessage = nil }
        } else if let notice = actions.notice {
            banner(notice, color: .text) { actions.notice = nil }
                .task(id: notice) {
                    try? await _Concurrency.Task.sleep(for: .seconds(5))
                    if !_Concurrency.Task.isCancelled { actions.notice = nil }
                }
        }
    }

    private func banner(_ text: String, color: ColorRole, close: @escaping () -> Void) -> some View {
        HStack(spacing: Spacing.medium) {
            Text(text)
                .font(TextRole.callout.font)
                .foregroundStyle(color.color)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Close", systemImage: "xmark", action: close)
                .labelStyle(.iconOnly)
                .frame(
                    minWidth: TrackerMetrics.current.minimumTarget, minHeight: TrackerMetrics.current.minimumTarget)
        }
        .padding(.leading, Spacing.xLarge)
        .padding(.trailing, Spacing.xSmall)
        .background(ColorRole.trackerGroupHeader.color)
    }
}
