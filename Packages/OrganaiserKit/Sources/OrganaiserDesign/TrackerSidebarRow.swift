import OrganaiserCore
import SwiftUI

/// What a row of the Tracker's sidebar shows: a view or a Project. Plain data.
public struct TrackerSidebarContent: Hashable, Sendable {
    public var title: String
    public var systemImage: String
    /// nil shows no count.
    public var count: Int?
    /// How VoiceOver reads the count when it is not of Tasks.
    private var spokenCount: String?

    public init(title: String, systemImage: String, count: Int? = nil) {
        self.title = title
        self.systemImage = systemImage
        self.count = count
    }

    public static func today(count: Int? = nil) -> TrackerSidebarContent {
        TrackerSidebarContent(title: "Today", systemImage: "sun.max", count: count)
    }

    public static func allTasks(count: Int? = nil) -> TrackerSidebarContent {
        TrackerSidebarContent(title: "All Tasks", systemImage: "square.stack", count: count)
    }

    /// Tasks without a Project.
    public static func withoutProject(count: Int? = nil) -> TrackerSidebarContent {
        TrackerSidebarContent(title: "No Project", systemImage: "tray", count: count)
    }

    public static func project(_ project: Project, count: Int? = nil) -> TrackerSidebarContent {
        TrackerSidebarContent(title: project.name, systemImage: "folder", count: count)
    }

    public static func savedView(_ view: SavedView) -> TrackerSidebarContent {
        TrackerSidebarContent(title: view.name, systemImage: view.icon.systemImage)
    }

    /// The Tasks written down but not created. Shown only while there are some.
    public static func drafts(count: Int) -> TrackerSidebarContent {
        var content = TrackerSidebarContent(
            title: "Drafts", systemImage: "square.and.pencil", count: count == 0 ? nil : count)
        content.spokenCount = String(count)
        return content
    }

    /// A view of the Tracker as the sidebar and the title of its screen name it.
    /// - Parameter todayCount: the only count shown; a day without Tasks shows none.
    public static func view(
        _ view: TrackerViewID, projects: [Project], epics: [EpicSummary] = [], savedViews: [SavedView] = [],
        todayCount: Int? = nil
    ) -> TrackerSidebarContent {
        switch view {
        case .today: .today(count: todayCount == 0 ? nil : todayCount)
        case .allTasks: .allTasks()
        case .withoutProject: .withoutProject()
        case .project(let id):
            projects.first { $0.id == id }.map { .project($0) }
                ?? TrackerSidebarContent(title: "Project", systemImage: "folder")
        case .epic(let id, _):
            TrackerSidebarContent(title: epics.first { $0.id == id }?.name ?? "Epic", systemImage: Self.epicImage)
        case .saved(let id):
            savedViews.first { $0.id == id }.map(savedView)
                ?? TrackerSidebarContent(title: "Saved view", systemImage: SavedViewIcon.view.systemImage)
        }
    }

    static let epicImage = "square.stack.3d.up"

    /// The epics of a Project, below it.
    public static let epics = TrackerSidebarContent(title: "Epics", systemImage: epicImage)

    /// Another part of the app, in the same sidebar.
    public static func area(_ area: Area) -> TrackerSidebarContent {
        TrackerSidebarContent(title: area.title, systemImage: area.systemImage)
    }

    /// What VoiceOver reads: "Today, 5 Tasks".
    public var sentence: String { count.map { "\(title), \(spokenCount ?? TaskCount.text($0))" } ?? title }
}

/// A row of the Tracker's sidebar: icon, title and, when known, the number of Tasks. `selected` is the view
/// that is open, `highlighted` the one under a dragged Task.
public struct TrackerSidebarRow: View {
    private let content: TrackerSidebarContent
    private let state: TrackerItemState
    private let metrics = TrackerMetrics.current

    @ScaledMetric(relativeTo: .body) private var iconWidth = TrackerMetrics.current.iconSize + 4

    public init(_ content: TrackerSidebarContent, state: TrackerItemState = []) {
        self.content = content
        self.state = state
    }

    private var isSelected: Bool { state.contains(.selected) }

    private var fill: ColorRole? {
        isSelected ? .sidebarSelected : TrackerItemStyle(state).fill
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control)
        HStack(spacing: Spacing.medium) {
            Image(systemName: content.systemImage)
                .foregroundStyle((isSelected ? ColorRole.text : .trackerTextSecondary).color)
                .frame(width: iconWidth)
            Text(content.title)
                .fontWeight(isSelected ? .medium : .regular)
                .foregroundStyle(ColorRole.text.color)
                .lineLimit(1)
            Spacer(minLength: Spacing.xSmall)
            if let count = content.count {
                Text(count, format: .number)
                    .font(metrics.keyFont.font)
                    .monospacedDigit()
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
                    .fixedSize()
            }
        }
        .font(metrics.titleFont.font)
        .padding(.horizontal, Spacing.medium)
        .frame(minHeight: max(metrics.minimumTarget, 28))
        .background {
            if let fill { shape.fill(fill.color) }
        }
        .overlay {
            if state.contains(.highlighted) {
                shape.strokeBorder(.tint, lineWidth: TrackerItemStyle.ringWidth)
            }
        }
        .contentShape(shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(content.sentence)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
