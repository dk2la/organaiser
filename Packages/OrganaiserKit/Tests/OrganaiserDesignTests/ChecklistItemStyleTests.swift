import OrganaiserDesign
import Testing

/// Completed Checklist items are struck through and dimmed (prototype `.cli.done`, `.grp .cl.done`).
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

    @Test func theTickIsTheAccentOnlyWhenDone() {
        #expect(ChecklistItemStyle(isDone: true).systemImage == "checkmark.circle.fill")
        #expect(ChecklistItemStyle(isDone: true).tickUsesAccent)
        #expect(ChecklistItemStyle(isDone: false).systemImage == "circle")
        #expect(!ChecklistItemStyle(isDone: false).tickUsesAccent)
        #expect(ChecklistItemStyle(isDone: false).tickColor == .textSecondary)
    }
}
