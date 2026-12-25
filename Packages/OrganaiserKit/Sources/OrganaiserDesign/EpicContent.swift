import OrganaiserCore
import SwiftUI

extension StatusMark {
    /// The state of an epic, in the shapes of the Status categories.
    public init(epic state: EpicState) {
        let category: StatusCategory = switch state {
        case .backlog: .backlog
        case .planned: .unstarted
        case .inProgress: .started
        case .completed: .completed
        case .canceled: .canceled
        }
        self.init(category)
        name = state.name
    }
}

/// What a row of a Project's epics shows: only what is set, without captions. Plain data.
public struct EpicRowContent: Hashable, Sendable {
    public var name: String
    public var state: StatusMark
    /// nil without a priority.
    public var priority: PriorityGlyph?
    /// nil while no Task of the epic counts.
    public var progress: ProgressContent?
    /// The target day, colored like a Deadline.
    public var target: TaskValue?

    public init(_ details: EpicDetails, on days: RelativeDays) {
        let epic = details.epic
        name = epic.name
        state = StatusMark(epic: epic.state)
        priority = epic.priority.map { PriorityGlyph($0) }
        progress = details.progress.map(ProgressContent.init)
        target = .deadline(epic.targetDay, isClosed: epic.state.isClosed, on: days)
        if let day = epic.targetDay { target?.spoken = "target day \(days.spoken(day))" }
    }

    /// The whole row as the one sentence VoiceOver reads.
    public var sentence: String {
        [name, state.name, priority?.name.lowercased(), progress?.spoken, target?.spoken]
            .compactMap(\.self).joined(separator: ", ")
    }
}

/// An epic in the list of a Project's epics.
public struct EpicRow: View {
    private let content: EpicRowContent
    private let state: TrackerItemState
    private let metrics = TrackerMetrics.current
    #if os(macOS)
    @ScaledMetric(relativeTo: .callout) private var progressWidth: CGFloat = 66
    #endif

    public init(_ content: EpicRowContent, state: TrackerItemState = []) {
        self.content = content
        self.state = state
    }

    public var body: some View {
        Group {
            #if os(macOS)
            HStack(spacing: metrics.iconSpacing) {
                StatusIcon(content.state)
                name.lineLimit(1)
                Spacer(minLength: Spacing.medium)
                priorityAndTarget
                // The column stays when it is empty, so the values of the rows line up.
                HStack(spacing: Spacing.small) { progress }
                    .frame(minWidth: progressWidth, alignment: .leading)
            }
            #else
            // The values below the name, as in the row of a Task.
            HStack(alignment: .firstTextBaseline, spacing: metrics.iconSpacing) {
                StatusIcon(content.state).alignmentGuide(.firstTextBaseline) { $0[.bottom] - $0.height * 0.14 }
                VStack(alignment: .leading, spacing: Spacing.xSmall) {
                    name.lineLimit(2)
                    if content.priority != nil || content.target != nil || content.progress != nil {
                        WrappingLayout(spacing: metrics.iconSpacing, lineSpacing: Spacing.xSmall) {
                            priorityAndTarget
                            if content.progress != nil { HStack(spacing: Spacing.small) { progress } }
                        }
                    }
                }
            }
            .padding(.vertical, Spacing.medium)
            #endif
        }
        .padding(.horizontal, metrics.horizontalPadding)
        .frame(maxWidth: .infinity, minHeight: metrics.rowMinHeight, alignment: .leading)
        .background {
            if let fill = TrackerItemStyle(state).fill {
                RoundedRectangle(cornerRadius: Radius.control).fill(fill.color)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(content.sentence)
    }

    private var name: some View {
        Text(content.name)
            .font(metrics.titleFont.font)
            .foregroundStyle(ColorRole.text.color)
    }

    @ViewBuilder private var priorityAndTarget: some View {
        if let priority = content.priority { PriorityIcon(priority) }
        if let target = content.target { TaskValueLabel(target) }
    }

    @ViewBuilder private var progress: some View {
        if let progress = content.progress {
            TaskPropertyIconView(.progress(progress.fraction))
            Text(progress.short)
                .font(metrics.valueFont.font)
                .monospacedDigit()
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
                .fixedSize()
        }
    }
}
