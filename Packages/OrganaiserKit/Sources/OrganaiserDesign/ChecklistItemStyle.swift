/// How a Checklist item looks: a completed one is struck through and dimmed to tertiary text, with an
/// accent tick (prototype `.cli.done`, `.grp .cl.done`). Plain data, testable without rendering.
public struct ChecklistItemStyle: Hashable, Sendable {
    public var isStruckThrough: Bool
    public var textColor: ColorRole
    public var systemImage: String
    /// The tick is the system accent (not a color role) when done.
    public var tickUsesAccent: Bool
    /// The tick's color when it is not the accent.
    public var tickColor: ColorRole

    public init(isDone: Bool) {
        isStruckThrough = isDone
        textColor = isDone ? .textTertiary : .text
        systemImage = isDone ? "checkmark.circle.fill" : "circle"
        tickUsesAccent = isDone
        tickColor = .textSecondary
    }
}
