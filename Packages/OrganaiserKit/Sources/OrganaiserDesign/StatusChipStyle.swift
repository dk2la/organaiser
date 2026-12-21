/// How a Status chip on the iPhone Tracker looks (prototype `.chip`): the selected Status filled with the
/// system accent and on-accent text, the others on the segment track with the count in secondary text.
/// Plain data, testable without rendering.
public struct StatusChipStyle: Hashable, Sendable {
    /// The fill is the system accent (not a color role) for the selected chip.
    public var usesAccentBackground: Bool
    /// The fill when it is not the accent.
    public var background: ColorRole
    public var textColor: ColorRole
    public var countColor: ColorRole
    /// The count's opacity: the prototype dims it on the selected chip.
    public var countOpacity: Double

    public init(isSelected: Bool) {
        usesAccentBackground = isSelected
        background = .segment
        textColor = isSelected ? .onAccent : .text
        countColor = isSelected ? .onAccent : .textSecondary
        countOpacity = isSelected ? 0.8 : 1
    }
}
