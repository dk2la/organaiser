import OrganaiserCore
import OrganaiserDesign
import Testing

/// The prototype's Status columns (`.colb`): a column color, the drop-target color under a dragged Task,
/// the name with the Task count, and "last 7 days" on the Done and Canceled columns only.
struct BoardColumnStyleTests {
    @Test func aColumnUsesTheColumnColor() {
        #expect(BoardColumnStyle.background(isDropTarget: false) == .column)
    }

    @Test func aColumnUnderADraggedTaskUsesTheDropTargetColor() {
        #expect(BoardColumnStyle.background(isDropTarget: true) == .dropTarget)
    }

    @Test func theCountIsSecondaryText() {
        #expect(BoardColumnStyle.countColor == .textSecondary)
        #expect(BoardColumnStyle.nameColor == .text)
    }

    @Test func onlyTheDoneAndCanceledColumnsSayTheyShowTheLastSevenDays() {
        #expect(BoardColumnStyle.subtitle(for: Fixtures.done.category) == "last 7 days")
        #expect(BoardColumnStyle.subtitle(for: Fixtures.canceled.category) == "last 7 days")
        #expect(BoardColumnStyle.subtitle(for: Fixtures.backlog.category) == nil)
        #expect(BoardColumnStyle.subtitle(for: Fixtures.toDo.category) == nil)
    }
}
