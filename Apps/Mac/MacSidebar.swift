import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The sidebar: the red Capture button, the other Areas, then the views of the Tracker and the Projects, which are
/// last because their number grows.
struct MacSidebar: View {
    let navigator: AppNavigator
    let tracker: TrackerModel
    let startCapture: () -> Void
    @State private var drafts: DraftListModel
    /// nil in a picture of the window.
    @Environment(HotkeysModel.self) private var hotkeys: HotkeysModel?

    init(navigator: AppNavigator, tracker: TrackerModel, startCapture: @escaping () -> Void) {
        self.navigator = navigator
        self.tracker = tracker
        self.startCapture = startCapture
        _drafts = State(initialValue: DraftListModel(commands: tracker.commands))
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 1) {
                ForEach(Area.allCases.filter { $0 != .tracker }) { area in
                    SidebarButton(
                        content: .area(area), isSelected: navigator.selectedArea == area
                    ) {
                        navigator.showStart(of: area)
                    }
                }
                header("Tracker") { UnpinnedViewsMenu(navigator: navigator, tracker: tracker) }
                view(.today)
                view(.allTasks)
                view(.withoutProject)
                PinnedViews(navigator: navigator, tracker: tracker)
                draftsRow
                header("Projects") {
                    Button("New Project", systemImage: "plus") { showProjects(.projects) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Create or edit Projects")
                }
                ForEach(tracker.projects) { project in
                    view(.project(project.id))
                        .contextMenu {
                            Button("Epics") { showEpics(of: project) }
                            Button("Project Settings…") { showProjects(.projectSettings(project.id)) }
                        }
                    ForEach(tracker.sprints(of: project.id)) { sprint in
                        let locale = tracker.commands.locale
                        view(.sprint(sprint.number, project: project.id), as: .sprint(sprint, in: locale))
                            .padding(.leading, Spacing.large)
                            .help("\(sprint.name), \(sprint.dates(in: locale))")
                            .accessibilityHint(project.name)
                    }
                    if tracker.hasEpics(project.id) {
                        SidebarButton(content: .epics, isSelected: projectOfShownEpics == project.id) {
                            showEpics(of: project)
                        }
                        .padding(.leading, Spacing.large)
                        .accessibilityLabel("Epics of \(project.name)")
                    }
                }
            }
            .padding(.horizontal, Spacing.mediumPlus)
            .padding(.bottom, Spacing.large)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            CaptureButton(placement: .sidebar(hint: hotkeys?.keys(for: .capture)?.text), action: startCapture)
                .padding(.horizontal, Spacing.mediumPlus)
                .padding(.bottom, Spacing.medium)
        }
        .task {
            await drafts.refresh()
            await drafts.followUpdates()
        }
    }

    private var showsDrafts: Bool { navigator.selectedArea == .tracker && navigator.path.last == .drafts }

    /// Out of the way while there are no drafts.
    @ViewBuilder private var draftsRow: some View {
        if showsDrafts || !drafts.drafts.isEmpty {
            SidebarButton(content: .drafts(count: drafts.drafts.count), isSelected: showsDrafts) {
                navigator.showStart(of: .tracker)
                navigator.open(.drafts)
            }
        }
    }

    private func view(_ view: TrackerViewID, as content: TrackerSidebarContent? = nil) -> some View {
        SidebarButton(
            content: content ?? .view(view, projects: tracker.projects, todayCount: tracker.todayCount),
            isSelected: navigator.selectedArea == .tracker && tracker.view == view && projectOfShownEpics == nil
                && !showsDrafts
        ) {
            tracker.open(view)
            navigator.show(.tracker)
        }
    }

    /// The Project whose epics are open instead of its Tasks.
    private var projectOfShownEpics: Project.ID? {
        navigator.selectedArea == .tracker ? tracker.projectOfShownEpics(on: navigator.path) : nil
    }

    private func showEpics(of project: Project) {
        tracker.open(.project(project.id))  // Going back leads to the Project.
        showProjects(.epics(project.id))
    }

    private func showProjects(_ route: AppRoute) {
        navigator.showStart(of: .tracker)
        navigator.open(route)
    }

    private func header(_ title: String, @ViewBuilder trailing: () -> some View = { EmptyView() }) -> some View {
        HStack {
            Text(title)
                .font(TextRole.subheadline.font.weight(.semibold))
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            trailing()
        }
        .padding(.horizontal, Spacing.medium)
        .padding(.top, Spacing.xLarge)
        .padding(.bottom, Spacing.xSmall)
    }
}

/// One entry of the sidebar, shown like the rows of the Tracker.
private struct SidebarButton: View {
    let content: TrackerSidebarContent
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            TrackerSidebarRow(content, state: isSelected ? .selected : isHovered ? .hovered : [])
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
