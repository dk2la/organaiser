import OrganaiserCore
import SwiftUI

/// What the header of a group of Tasks shows. Plain data.
public struct TrackerGroupHeaderContent: Hashable, Sendable {
    public enum Icon: Hashable, Sendable {
        case status(StatusMark)
        case priority(PriorityGlyph)
        case label(LabelColor)
        case symbol(String)
    }

    public var name: String
    /// nil for a group that has no icon, such as "Overdue" in Today.
    public var icon: Icon?
    public var count: Int
    /// The sum of the estimates; nil where no Project uses them.
    public var points: Int?

    public init(name: String, icon: Icon? = nil, count: Int, points: Int? = nil) {
        self.name = name
        self.icon = icon
        self.count = count
        self.points = points
    }

    /// The group of a Status or, across Projects, of a category.
    public init(status: StatusMark, count: Int) {
        self.init(name: status.name, icon: .status(status), count: count)
    }

    /// The header of a group of `result`, whatever its Tasks are grouped by.
    public init(_ group: TaskGroup, in result: ViewResult, on days: RelativeDays) {
        if let status = result.status(of: group) {
            self.init(status: StatusMark(status, in: result.statuses), count: group.count)
            points = group.points
            return
        }
        let icon: Icon? = switch group.property {
        case .statusCategory: result.category(of: group).map { .status(StatusMark($0)) }
        case .priority: .priority(PriorityGlyph(group.value.flatMap(Priority.init(rawValue:))))
        case .project: .symbol(group.value == nil ? "tray" : "folder")
        case .label:
            result.labels.first { $0.id.uuidString == group.value }.map { .label($0.color) } ?? .symbol("tag")
        case .sprint: .symbol((result.sprint(of: group)?.phase ?? .current).systemImage)
        case .today, nil: nil
        case let property?:
            if case .symbol(let name) = TaskPropertyIcon(.property(property)) { .symbol(name) } else { nil }
        }
        let day = group.value.flatMap { Day($0) }
        self.init(name: day.map(days.relative) ?? group.name, icon: icon, count: group.count, points: group.points)
    }

    /// What VoiceOver reads: "To Do, 4 Tasks, 12 points".
    public var sentence: String {
        let sum = points.map { ", " + EstimateValue.text($0) } ?? ""
        return "\(name), \(TaskCount.text(count))\(sum)"
    }
}

/// A number of Tasks in words, for VoiceOver.
enum TaskCount {
    static func text(_ count: Int) -> String {
        switch count {
        case 0: "no Tasks"
        case 1: "1 Task"
        default: "\(count) Tasks"
        }
    }
}

/// The header of a group of Tasks: icon, name, count and, when it can take new Tasks, a `+` button.
public struct TrackerGroupHeader: View {
    /// Where the header stands.
    public enum Placement: Sendable {
        /// Over the rows of a list, on a quiet strip.
        case list
        /// Over a column of the board, without a background.
        case column
        /// Over a part of a list's group: lighter than the header of the group.
        case part
    }

    private let content: TrackerGroupHeaderContent
    private let placement: Placement
    private let isDropTarget: Bool
    private let onAdd: (() -> Void)?
    private let metrics = TrackerMetrics.current

    /// - Parameters:
    ///   - isDropTarget: a dragged Task is over the group.
    ///   - onAdd: creates a Task in this group; nil shows no `+`.
    public init(
        _ content: TrackerGroupHeaderContent, placement: Placement = .list, isDropTarget: Bool = false,
        onAdd: (() -> Void)? = nil
    ) {
        self.content = content
        self.placement = placement
        self.isDropTarget = isDropTarget
        self.onAdd = onAdd
    }

    public var body: some View {
        HStack(spacing: Spacing.medium) {
            HStack(spacing: metrics.iconSpacing) {
                TrackerGroupIcon(content.icon)
                Text(content.name)
                    .font((placement == .part ? metrics.titleFont : metrics.headerFont).font)
                    .foregroundStyle(ColorRole.text.color)
                    .lineLimit(1)
                Text(content.count, format: .number)
                    .font(metrics.keyFont.font)
                    .monospacedDigit()
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
                    .fixedSize()
                if let points = content.points { EstimateSum(points) }
            }
            .padding(.vertical, Spacing.xSmall)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(content.sentence)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if let onAdd {
                Button("New Task in \(content.name)", systemImage: "plus", action: onAdd)
                    .buttonStyle(TrackerAddButtonStyle())
            }
        }
        // The icon stands over the priorities or Status icons of the rows, or the text of the cards.
        .padding(.leading, placement == .column ? TaskBoardCard.horizontalPadding : metrics.horizontalPadding)
        .padding(.trailing, onAdd == nil ? metrics.horizontalPadding : Spacing.xSmall)
        .frame(minHeight: max(metrics.minimumTarget, 32))
        .background {
            if placement == .list {
                let strip = (isDropTarget ? ColorRole.dropTarget : .trackerGroupHeader).color
                #if os(macOS)
                RoundedRectangle(cornerRadius: Radius.control).fill(strip)
                #else
                strip
                #endif
            }
        }
    }
}

/// The icon of a group of Tasks; nothing for a group without one.
struct TrackerGroupIcon: View {
    private let icon: TrackerGroupHeaderContent.Icon?

    init(_ icon: TrackerGroupHeaderContent.Icon?) {
        self.icon = icon
    }

    var body: some View {
        switch icon {
        case .status(let mark): StatusIcon(mark)
        case .priority(let glyph): PriorityIcon(glyph)
        case .label(let color): TaskPropertyIconView(.labels([color]))
        case .symbol(let name):
            Image(systemName: name)
                .font(TrackerMetrics.current.keyFont.font)
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
        case nil: EmptyView()
        }
    }
}

/// The sum of the estimates of a group, next to its count.
struct EstimateSum: View {
    private let points: Int

    init(_ points: Int) {
        self.points = points
    }

    var body: some View {
        HStack(spacing: Spacing.xSmall) {
            Image(systemName: "triangle").imageScale(.small)
            Text(points, format: .number).monospacedDigit()
        }
        .font(TrackerMetrics.current.keyFont.font)
        .foregroundStyle(ColorRole.trackerTextSecondary.color)
        .fixedSize()
        .help("Points of the estimates")
    }
}

/// The `+` of a group: an icon that lights up under the pointer and gives way a little when pressed.
public struct TrackerAddButtonStyle: ButtonStyle {
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        let side = TrackerMetrics.current.minimumTarget
        configuration.label
            .labelStyle(.iconOnly)
            .font(TrackerMetrics.current.titleFont.font)
            .foregroundStyle((isHovered ? ColorRole.text : .trackerTextSecondary).color)
            .frame(minWidth: side, minHeight: side)
            .background {
                if isHovered {
                    RoundedRectangle(cornerRadius: Radius.small).fill(ColorRole.trackerHighlight.color)
                }
            }
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .onHover { isHovered = $0 }
    }
}
