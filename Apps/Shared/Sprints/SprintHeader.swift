import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The top of the open view when that is one of a sprint, and otherwise nothing.
struct OpenSprintHeader: View {
    let tracker: TrackerModel

    var body: some View {
        if case .sprint(let number, let project) = tracker.view {
            SprintHeader(commands: tracker.commands, projectID: project, number: number) {
                tracker.open(.sprint($0, project: project))
            }
            .id(tracker.view)
        }
    }
}

/// The top of a sprint's view, above its Tasks: its days, the way to the sprints before and after, and its graph or,
/// for an upcoming one, its capacity. The graph can be hidden, to leave the room to the Tasks.
struct SprintHeader: View {
    @State private var model: SprintReportModel
    @AppStorage("showsSprintGraph") private var showsGraph = true
    @Environment(\.dynamicTypeSize) private var textSize
    private let locale: Locale
    private let open: (Int) -> Void

    /// - Parameter open: opens the view of another sprint of the Project, by its number.
    init(commands: CommandLayer, projectID: Project.ID, number: Int, open: @escaping (Int) -> Void) {
        self.open = open
        locale = commands.locale
        _model = State(initialValue: SprintReportModel(commands: commands, projectID: projectID, number: number))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let report = model.report {
                let content = SprintContent(report, on: RelativeDays(now: .now, timeZone: .current, locale: locale))
                VStack(alignment: .leading, spacing: Spacing.large) {
                    bar(content, of: report.sprint)
                    if textSize.isAccessibilitySize { time(content, of: report.sprint) }
                    if showsGraph { details(content) }
                }
                .padding(.horizontal, Spacing.xLarge)
                .padding(.vertical, Spacing.mediumPlus)
                Divider()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ColorRole.background.color)
        .task { await model.follow() }
        .onReceive(
            NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)
        ) { _ in _Concurrency.Task { await model.refresh() } }
    }

    private func bar(_ content: SprintContent, of sprint: Sprint) -> some View {
        HStack(spacing: Spacing.medium) {
            step("Previous Sprint", "chevron.left", to: model.previous)
            Menu {
                ForEach(model.sprints.reversed()) { other in
                    Button("\(other.name) (\(other.phase.name))", systemImage: other.phase.systemImage) {
                        open(other.number)
                    }
                }
            } label: {
                Text(sprint.name).fontWeight(.semibold).foregroundStyle(ColorRole.text.color)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityHint("Choose another sprint")
            step("Next Sprint", "chevron.right", to: model.next)
            if !textSize.isAccessibilitySize { time(content, of: sprint).lineLimit(1) }
            Spacer(minLength: 0)
            Button(
                showsGraph ? "Hide Progress" : "Show Progress", systemImage: showsGraph ? "chevron.up" : "chevron.down"
            ) { showsGraph.toggle() }
                .modifier(SmallButton())
        }
        .font(TextRole.callout.font)
    }

    /// When the sprint is, as far as there is room.
    private func time(_ content: SprintContent, of sprint: Sprint) -> some View {
        let dates = sprint.dates(in: locale)
        return ViewThatFits(in: .horizontal) {
            Text([sprint.phase.name, dates, content.time].compactMap(\.self).joined(separator: " · "))
            Text(content.time ?? dates)
        }
        .font(TextRole.callout.font)
        .foregroundStyle(ColorRole.trackerTextSecondary.color)
    }

    @ViewBuilder
    private func details(_ content: SprintContent) -> some View {
        if let graph = content.graph { SprintGraph(graph) }
        if let capacity = content.capacity { SprintCapacityView(capacity) }
        if let text = content.outcome ?? content.message {
            Text(text)
                .font(TextRole.callout.font)
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
        }
    }

    private func step(_ title: String, _ image: String, to sprint: Sprint?) -> some View {
        Button(title, systemImage: image) {
            if let sprint { open(sprint.number) }
        }
        .modifier(SmallButton())
        .disabled(sprint == nil)
    }
}

/// An icon that is easy to hit.
private struct SmallButton: ViewModifier {
    func body(content: Content) -> some View {
        content
            .labelStyle(SmallIconLabelStyle())
            .buttonStyle(.borderless)
    }

    private struct SmallIconLabelStyle: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.icon
                .frame(
                    minWidth: TrackerMetrics.current.minimumTarget, minHeight: TrackerMetrics.current.minimumTarget)
                .contentShape(.rect)
        }
    }
}

private extension SprintPhase {
    var name: String {
        switch self {
        case .past: "Completed"
        case .current: "Current"
        case .upcoming: "Upcoming"
        }
    }
}
