import SwiftUI

/// How a chip the user switches on and off looks (prototype `.chip`): on is filled with the system
/// accent and on-accent text, off sits on its track with plain text. Plain data, testable without
/// rendering; `fill` is the background a view draws.
public struct SelectableChipStyle: Hashable, Sendable {
    /// The fill is the system accent (not a color role) for a chip that is on.
    public var usesAccentBackground: Bool
    /// The fill when it is not the accent.
    public var background: ColorRole
    public var textColor: ColorRole

    /// A round chip's diameter, e.g. a weekday in the recurrence picker.
    public static let circleDiameter: CGFloat = 28

    /// `track` is the fill of a chip that is off, e.g. `.segment` for the Status chips, `.chip` for weekdays.
    public init(isSelected: Bool, track: ColorRole) {
        usesAccentBackground = isSelected
        background = track
        textColor = isSelected ? .onAccent : .text
    }

    /// The background to draw: the tint for a chip that is on, its track otherwise.
    public var fill: AnyShapeStyle {
        usesAccentBackground ? AnyShapeStyle(.tint) : AnyShapeStyle(background.color)
    }
}
