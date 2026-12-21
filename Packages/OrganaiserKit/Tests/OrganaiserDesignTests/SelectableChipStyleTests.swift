import OrganaiserDesign
import Testing

/// A chip the user switches on and off, such as a weekday in the recurrence picker: on is the system
/// accent with on-accent text, off sits on its track with plain text.
struct SelectableChipStyleTests {
    @Test func anOnChipIsTheAccentWithOnAccentText() {
        let style = SelectableChipStyle(isSelected: true, track: .chip)

        #expect(style.usesAccentBackground)
        #expect(style.textColor == .onAccent)
    }

    @Test func anOffChipSitsOnItsTrack() {
        let style = SelectableChipStyle(isSelected: false, track: .chip)

        #expect(!style.usesAccentBackground)
        #expect(style.background == .chip)
        #expect(style.textColor == .text)
    }

    @Test func statusChipsAreSelectableChipsOnTheSegmentTrack() {
        #expect(StatusChipStyle(isSelected: true).chip == SelectableChipStyle(isSelected: true, track: .segment))
        #expect(StatusChipStyle(isSelected: false).chip == SelectableChipStyle(isSelected: false, track: .segment))
    }
}
