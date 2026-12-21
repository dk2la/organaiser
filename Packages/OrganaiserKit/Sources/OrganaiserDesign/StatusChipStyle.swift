/// How a Status chip on the iPhone Tracker looks (prototype `.chip`): a selectable chip on the segment
/// track, plus its Task count in secondary text (on-accent and dimmed on the selected chip).
/// Plain data, testable without rendering.
public struct StatusChipStyle: Hashable, Sendable {
    /// The chip's fill and text.
    public var chip: SelectableChipStyle
    public var countColor: ColorRole
    /// The count's opacity: the prototype dims it on the selected chip.
    public var countOpacity: Double

    public init(isSelected: Bool) {
        chip = SelectableChipStyle(isSelected: isSelected, track: .segment)
        countColor = isSelected ? .onAccent : .textSecondary
        countOpacity = isSelected ? 0.8 : 1
    }

    /// The fill is the system accent (not a color role) for the selected chip.
    public var usesAccentBackground: Bool { chip.usesAccentBackground }
    /// The fill when it is not the accent.
    public var background: ColorRole { chip.background }
    public var textColor: ColorRole { chip.textColor }
}
