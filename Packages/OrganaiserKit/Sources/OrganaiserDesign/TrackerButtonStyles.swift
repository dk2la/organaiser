import SwiftUI

/// A row that opens or chooses something: it darkens while it is pressed.
public struct TrackerRowButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background { if configuration.isPressed { ColorRole.trackerHighlight.color } }
    }
}

/// A property of the Task page on the iPhone: a thin frame shows that it can be tapped. The target is larger than
/// what is drawn.
public struct TrackerChipButtonStyle: ButtonStyle {
    private static let height: CGFloat = 34

    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.large)
        configuration.label
            .padding(.horizontal, Spacing.mediumPlus)
            .padding(.vertical, Spacing.xSmall)
            .frame(minHeight: Self.height)
            .background((configuration.isPressed ? ColorRole.trackerHighlight : .background).color, in: shape)
            .overlay { shape.strokeBorder(ColorRole.trackerBorder.color) }
            .padding(.vertical, max((TrackerMetrics.current.minimumTarget - Self.height) / 2, 0))
            .contentShape(Rectangle())
    }
}
