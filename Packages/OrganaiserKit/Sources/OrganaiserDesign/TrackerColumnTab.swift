import SwiftUI

/// One column of the board in the strip over it on the iPhone, where one column shows at a time: Status icon, name
/// and count, and the sum of the estimates in the shown one. The shown one is filled. Use it as the label of a button.
public struct TrackerColumnTab: View {
    private let content: TrackerGroupHeaderContent
    private let isShown: Bool
    private let metrics = TrackerMetrics.current

    /// The capsule's height at the default text size.
    private static let height: CGFloat = 34

    public init(_ content: TrackerGroupHeaderContent, isShown: Bool) {
        self.content = content
        self.isShown = isShown
    }

    public var body: some View {
        HStack(spacing: Spacing.small) {
            TrackerGroupIcon(content.icon)
            Text(content.name)
                .font(metrics.headerFont.font.weight(isShown ? .semibold : .regular))
                .foregroundStyle((isShown ? ColorRole.text : .trackerTextSecondary).color)
            Text(content.count, format: .number)
                .font(metrics.keyFont.font)
                .monospacedDigit()
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
            // Only here: the others need their room for the names.
            if isShown, let points = content.points { EstimateSum(points) }
        }
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, Spacing.large)
        .frame(minHeight: Self.height)
        .background { if isShown { Capsule().fill(ColorRole.trackerHighlight.color) } }
        .frame(minHeight: metrics.minimumTarget)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(content.sentence)
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }
}
