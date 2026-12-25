import OrganaiserDesign
import Testing

/// Completed Checklist items are struck through and dimmed (`.b.todo.done` in the redesign prototype).
struct ChecklistItemStyleTests {
    @Test func aCompletedItemIsStruckThroughInTertiaryText() {
        let style = ChecklistItemStyle(isDone: true)

        #expect(style.isStruckThrough)
        #expect(style.textColor == .textTertiary)
    }

    @Test func anOpenItemIsPlainPrimaryText() {
        let style = ChecklistItemStyle(isDone: false)

        #expect(!style.isStruckThrough)
        #expect(style.textColor == .text)
    }
}
