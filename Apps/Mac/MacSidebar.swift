import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The sidebar of the redesign prototype (`aside`): Quick entry, Notes, Calendar and Tracker, then the Projects. While
/// the Tracker is open its views are below it, and below a Project its sprints and epics.
struct MacSidebar: View {
    let navigator: AppNavigator
    let tracker: TrackerModel
    let perform: (AppAction) -> Void
    @State private var drafts: DraftListModel
    @State private var notes: NoteCountModel

    static let width: CGFloat = 216
    /// The traffic lights of the window are above the first row.
    private static let topInset: CGFloat = 40

    init(navigator: AppNavigator, tracker: TrackerModel, perform: @escaping (AppAction) -> Void) {
        self.navigator = navigator
        self.tracker = tracker
        self.perform = perform
        _notes = State(initialValue: NoteCountModel(commands: tracker.commands))
        _drafts = State(initialValue: DraftListModel(commands: tracker.commands))
    }

    var body: some View {
        VStack(spacing: 0) {
            QuickEntryRow { perform(.quickEntry) }
                .padding(.bottom, Spacing.mediumPlus)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    area(.notes, count: notes.count)
                    area(.calendar)
                    trackerRows
                    header("Projects") {
                        IconButton(AppAction.newProject.title, systemImage: "plus") { perform(.newProject) }
                    }
                    ForEach(tracker.projects) { projectRows($0) }
                }
            }
            .scrollIndicators(.never)
            MoreMenu(navigator: navigator)
        }
        .padding(.horizontal, Spacing.medium)
        .padding(.top, Self.topInset)
        .padding(.bottom, Spacing.medium)
        .frame(width: Self.width)
        .background {
            ColorRole.sidebar.color.gesture(WindowDragGesture())
        }
        .edgeLine(.trailing)
        .task {
            await drafts.refresh()
            await drafts.followUpdates()
        }
        .task { await notes.follow() }
    }

    private var isInTracker: Bool { navigator.selectedArea == .tracker }
    /// The settings of the app are a page over an Area, but no part of it.
    private var isInSettings: Bool { if case .settings? = navigator.path.last { true } else { false } }

    // MARK: Areas

    private func area(_ area: Area, count: Int? = nil) -> some View {
        SidebarButton(
            content: areaRow(area, count: count),
            isSelected: navigator.selectedArea == area && !isInSettings
                && (area != .notes || navigator.noteProject == nil)
        ) {
            if area == .notes { navigator.noteProject = nil }
            navigator.showStart(of: area)
        }
    }

    /// The count is a detail, not a number of Tasks.
    private func areaRow(_ area: Area, count: Int?) -> TrackerSidebarContent {
        var content = TrackerSidebarContent.area(area)
        content.detail = count.flatMap { $0 == 0 ? nil : String($0) }
        return content
    }

    @ViewBuilder private var trackerRows: some View {
        SidebarButton(
            content: areaRow(.tracker, count: tracker.todayCount),
            isSelected: false
        ) {
            navigator.showStart(of: .tracker)
        }
        .contextMenu { UnpinnedViewsMenu(navigator: navigator, tracker: tracker) }
        if isInTracker {
            Group {
                view(.today)
                view(.allTasks)
                view(.withoutProject)
                PinnedViews(navigator: navigator, tracker: tracker)
                draftsRow
            }
            .padding(.leading, Spacing.large)
        }
    }

    private var showsDrafts: Bool { isInTracker && navigator.path.last == .drafts }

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
            isSelected: isInTracker && !isInSettings && tracker.view == view && projectOfShownEpics == nil
                && !showsDrafts
        ) {
            tracker.open(view)
            navigator.show(.tracker)
        }
    }

    // MARK: Projects

    /// In Notes a Project filters the Notes, elsewhere it opens its Tasks.
    @ViewBuilder
    private func projectRows(_ project: Project) -> some View {
        Group {
            if navigator.selectedArea == .notes {
                SidebarButton(
                    content: .project(project), isSelected: navigator.noteProject == project.id && !isInSettings
                ) {
                    navigator.noteProject = project.id
                    navigator.showStart(of: .notes)
                }
            } else {
                view(.project(project.id))
            }
        }
        .contextMenu {
            Button("Epics") { showEpics(of: project) }
            Button("Project Settings…") { showInTracker(.projectSettings(project.id)) }
        }
        if isInTracker {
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

    /// The Project whose epics are open instead of its Tasks.
    private var projectOfShownEpics: Project.ID? {
        isInTracker ? tracker.projectOfShownEpics(on: navigator.path) : nil
    }

    private func showEpics(of project: Project) {
        tracker.open(.project(project.id))  // Going back leads to the Project.
        showInTracker(.epics(project.id))
    }

    private func showInTracker(_ route: AppRoute) {
        navigator.showStart(of: .tracker)
        navigator.open(route)
    }

    /// `.head`
    private func header(_ title: String, @ViewBuilder trailing: () -> some View) -> some View {
        HStack {
            Text(title)
                .font(TextRole.subheadline.font)
                .fontWeight(.semibold)
                .foregroundStyle(ColorRole.textSecondary.color)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            trailing()
        }
        .padding(.horizontal, Spacing.medium)
        .padding(.top, Spacing.xLarge)
        .padding(.bottom, Spacing.xSmall)
    }
}

/// `.nav.quick`: opens quick entry.
private struct QuickEntryRow: View {
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        Button(action: action) {
            HStack(spacing: 9) {
                AppIcon(.bolt).foregroundStyle(ColorRole.textSecondary.color)
                Text("Quick entry").foregroundStyle(ColorRole.text.color)
                Spacer(minLength: Spacing.medium)
                KeyCap("Q")
            }
            .font(TextRole.body.font)
            .padding(.horizontal, Spacing.medium)
            .frame(height: 34)
            .background(ColorRole.background.color, in: shape)
            .overlay { shape.strokeBorder(ColorRole.separator.color) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Quick entry")
    }
}

/// What the prototype does not show, out of the way at the bottom, where it has its note.
private struct MoreMenu: View {
    let navigator: AppNavigator
    @State private var isHovered = false

    var body: some View {
        Menu {
            ForEach([Area.capture, .activityLog, .trash]) { area in
                Button(area.title) { navigator.showStart(of: area) }
            }
            Divider()
            Button("Settings…") { navigator.open(settings: .hotkeys) }
        } label: {
            TrackerSidebarRow(
                TrackerSidebarContent(title: shownTitle ?? "More", systemImage: "ellipsis"),
                state: shownTitle != nil ? .selected : isHovered ? .hovered : [])
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .onHover { isHovered = $0 }
    }

    /// What of it is on the screen.
    private var shownTitle: String? {
        if case .settings? = navigator.path.last { return "Settings" }
        let areas: [Area] = [.capture, .activityLog, .trash]
        return areas.first { $0 == navigator.selectedArea }?.title
    }
}

/// One entry of the sidebar (`.nav`).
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
