import SwiftUI

/// The line where dragged Tasks will land: over the edge of a row or a card, or at the start of an empty group.
public struct DropLine: View {
    public static let thickness: CGFloat = 2
    private static let knobSize: CGFloat = 8
    /// How far the knob stands out over each side of the line.
    public static let overhang = (knobSize - thickness) / 2

    public init() {}

    public var body: some View {
        Capsule()
            .fill(.tint)
            .frame(height: Self.thickness)
            .padding(.leading, Self.knobSize - Self.thickness)
            .overlay(alignment: .leading) {
                Circle().strokeBorder(.tint, lineWidth: Self.thickness)
                    .frame(width: Self.knobSize, height: Self.knobSize)
            }
            // The knob stands out over both sides, so that the line takes the same room everywhere.
            .frame(height: Self.thickness)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Why a group does not take the dragged Tasks.
public struct DropRefusal: View {
    private let reason: String

    public init(_ reason: String) {
        self.reason = reason
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control)
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            Image(systemName: "nosign").foregroundStyle(ColorRole.danger.color)
            Text(reason).foregroundStyle(ColorRole.text.color)
        }
        .font(TrackerMetrics.current.valueFont.font)
        .padding(.horizontal, Spacing.mediumPlus)
        .padding(.vertical, Spacing.xSmall)
        .background(ColorRole.card.color, in: shape)
        .overlay { shape.strokeBorder(ColorRole.trackerBorder.color) }
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }
}

/// What hangs at the pointer while Tasks are dragged: the card of the one the user took hold of, and how many go.
public struct DraggedTasks: View {
    private let content: TaskItemContent
    private let count: Int

    public init(_ content: TaskItemContent, count: Int) {
        self.content = content
        self.count = count
    }

    public var body: some View {
        TaskBoardCard(content)
            .background(alignment: .bottom) {
                if count > 1 {
                    let shape = RoundedRectangle(cornerRadius: Radius.card)
                    shape.fill(ColorRole.card.color)
                        .overlay { shape.strokeBorder(ColorRole.trackerBorder.color) }
                        .padding(.horizontal, Spacing.small)
                        .offset(y: Spacing.xSmall)
                }
            }
            .overlay(alignment: .topTrailing) {
                if count > 1 {
                    Text(count, format: .number)
                        .font(TrackerMetrics.current.keyFont.font)
                        .monospacedDigit()
                        .foregroundStyle(ColorRole.onAccent.color)
                        .padding(.horizontal, Spacing.small)
                        .padding(.vertical, Spacing.tiny)
                        .background(.tint, in: Capsule())
                        .padding(Spacing.small)
                }
            }
            // Room for the card below, so that the picture is not cut off.
            .padding(.bottom, count > 1 ? Spacing.xSmall : 0)
    }
}
