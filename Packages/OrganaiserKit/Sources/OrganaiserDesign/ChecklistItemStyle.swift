/// How the text of a Checklist item looks: that of a completed one is struck through and dimmed (`.b.todo.done`).
/// Plain data, testable without rendering. `CheckBox` draws the square before it.
public struct ChecklistItemStyle: Hashable, Sendable {
    public var isStruckThrough: Bool
    public var textColor: ColorRole

    public init(isDone: Bool) {
        isStruckThrough = isDone
        textColor = isDone ? .textTertiary : .text
    }
}
