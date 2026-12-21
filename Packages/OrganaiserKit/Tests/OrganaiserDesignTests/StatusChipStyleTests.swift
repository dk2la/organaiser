import OrganaiserDesign
import Testing

/// The iPhone Tracker's Status chips (prototype `.chip`): the selected Status in the accent with white
/// text, the others on the segment track with a secondary count.
struct StatusChipStyleTests {
    @Test func theSelectedChipIsTheAccentWithOnAccentText() {
        let style = StatusChipStyle(isSelected: true)

        #expect(style.usesAccentBackground)
        #expect(style.textColor == .onAccent)
        #expect(style.countColor == .onAccent)
    }

    @Test func otherChipsSitOnTheSegmentTrack() {
        let style = StatusChipStyle(isSelected: false)

        #expect(!style.usesAccentBackground)
        #expect(style.background == .segment)
        #expect(style.textColor == .text)
        #expect(style.countColor == .textSecondary)
    }
}
