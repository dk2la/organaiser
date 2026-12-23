import SwiftUI

/// A Task in the Tracker's list. On the Mac one line: priority, Task key, Status and title, then on the
/// right the values that are set. The iPhone is too narrow for that, so the key, priority and values go
/// below the title.
public struct TaskRow: View {
    private let content: TaskItemContent
    private let state: TrackerItemState
    private let metrics = TrackerMetrics.current

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Keeps the titles of most rows in line; a longer key takes the room it needs.
    @ScaledMetric(relativeTo: .callout) private var keyWidth: CGFloat = 54
    @ScaledMetric(relativeTo: .body) private var iconSize = TrackerMetrics.current.iconSize

    public init(_ content: TaskItemContent, state: TrackerItemState = []) {
        self.content = content
        self.state = state
    }

    private var style: TrackerItemStyle { TrackerItemStyle(state) }

    public var body: some View {
        layout
            .padding(.horizontal, metrics.horizontalPadding)
            .frame(maxWidth: .infinity, minHeight: metrics.rowMinHeight, alignment: .leading)
            .background(style.fillStyle, in: shape)
            .overlay {
                if style.showsRing { shape.strokeBorder(.tint, lineWidth: TrackerItemStyle.ringWidth) }
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(content.sentence)
            .accessibilityAddTraits(state.contains(.selected) ? .isSelected : [])
    }

    #if os(macOS)
    private let shape = RoundedRectangle(cornerRadius: Radius.control)

    private var layout: some View {
        HStack(spacing: metrics.iconSpacing) {
            // The places of the checkmark and the priority stay when they are empty, so keys and titles line up.
            ZStack {
                if style.showsCheckmark { SelectionCheckmark() }
            }
            .frame(width: iconSize)
            ZStack {
                if let priority = content.priority { PriorityIcon(priority) }
            }
            .frame(width: iconSize)
            if content.showsKey { key.frame(minWidth: keyWidth, alignment: .leading) }
            if let status = content.status { StatusIcon(status) }
            Text(content.title)
                .font(metrics.titleFont.font)
                .foregroundStyle(ColorRole.text.color)
                .lineLimit(1)
            // Below the others, so that these two share the room.
            Spacer(minLength: Spacing.medium).layoutPriority(-1)
            TrailingValuesLayout(spacing: Spacing.large) { values }
        }
    }
    #else
    private let shape = Rectangle()

    private var layout: some View {
        HStack(alignment: .firstTextBaseline, spacing: metrics.iconSpacing) {
            if style.showsCheckmark { SelectionCheckmark() }
            if let status = content.status {
                StatusIcon(status).alignmentGuide(.firstTextBaseline) { $0[.bottom] - $0.height * 0.14 }
            }
            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                Text(content.title)
                    .font(metrics.titleFont.font)
                    .foregroundStyle(ColorRole.text.color)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                WrappingLayout(spacing: Spacing.mediumPlus) {
                    if content.showsKey { key }
                    if let priority = content.priority { PriorityIcon(priority) }
                    values
                }
            }
        }
        .padding(.vertical, Spacing.mediumPlus)
    }
    #endif

    private var key: some View { TrackerKeyLabel(content.key) }

    private var values: some View {
        ForEach(content.values, id: \.self) { TaskValueLabel($0) }
    }
}

/// A Task key in the Tracker: quiet, with digits of equal width.
struct TrackerKeyLabel: View {
    private let key: String

    init(_ key: String) {
        self.key = key
    }

    var body: some View {
        Text(key)
            .font(TrackerMetrics.current.keyFont.font)
            .monospacedDigit()
            .foregroundStyle(ColorRole.trackerTextSecondary.color)
            .lineLimit(1)
            .fixedSize()
    }
}
