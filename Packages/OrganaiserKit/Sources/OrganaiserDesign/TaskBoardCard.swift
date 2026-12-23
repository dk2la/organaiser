import SwiftUI

/// A Task on the Tracker's board: the Task key, up to three lines of title, then the values that are set.
public struct TaskBoardCard: View {
    private let content: TaskItemContent
    private let state: TrackerItemState
    private let metrics = TrackerMetrics.current

    static let horizontalPadding: CGFloat = Spacing.large

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(_ content: TaskItemContent, state: TrackerItemState = []) {
        self.content = content
        self.state = state
    }

    private var showsStatus: Bool { content.showsStatusOnCard && content.status != nil }
    private var priority: PriorityGlyph? { content.showsPriorityOnCard ? content.priority : nil }
    private var style: TrackerItemStyle { TrackerItemStyle(state) }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.card) }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            if content.showsKey || showsStatus {
                HStack(spacing: metrics.iconSpacing) {
                    if showsStatus, let status = content.status { StatusIcon(status) }
                    if content.showsKey { TrackerKeyLabel(content.key) }
                }
            }
            Text(content.title)
                .font(metrics.titleFont.font)
                .foregroundStyle(ColorRole.text.color)
                .multilineTextAlignment(.leading)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 3)
                .fixedSize(horizontal: false, vertical: true)
            if priority != nil || !content.values.isEmpty {
                WrappingLayout(spacing: Spacing.mediumPlus) {
                    if let priority { PriorityIcon(priority) }
                    ForEach(content.values, id: \.self) { TaskValueLabel($0) }
                }
                .padding(.top, Spacing.tiny)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Self.horizontalPadding)
        .padding(.vertical, Spacing.mediumPlus)
        .overlay(alignment: .topTrailing) {
            if style.showsCheckmark { SelectionCheckmark().padding(Spacing.mediumPlus) }
        }
        .background(style.fillStyle, in: shape)
        .background(ColorRole.card.color, in: shape)
        .overlay {
            if style.showsRing {
                shape.strokeBorder(.tint, lineWidth: TrackerItemStyle.ringWidth)
            } else {
                shape.strokeBorder(ColorRole.trackerBorder.color)
            }
        }
        .contentShape(shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(content.sentence)
        .accessibilityAddTraits(state.contains(.selected) ? .isSelected : [])
    }
}
