import OrganaiserDesign
import Testing

/// How a row or card shows that it is hovered, highlighted or selected. Each state can hold at the same
/// time as the others, and none but hovering relies on a fill alone.
struct TrackerItemStyleTests {
    @Test func aNormalItemHasNoFillRingOrCheckmark() {
        let style = TrackerItemStyle([])

        #expect(style.fill == nil)
        #expect(!style.usesAccentFill && !style.showsRing && !style.showsCheckmark)
    }

    @Test func aHoveredItemOnlyGetsAFill() {
        let style = TrackerItemStyle(.hovered)

        #expect(style.fill == .trackerHover)
        #expect(!style.showsRing && !style.showsCheckmark)
    }

    @Test func aHighlightedItemGetsARing() {
        let style = TrackerItemStyle([.highlighted, .hovered])

        #expect(style.fill == .trackerHighlight)
        #expect(style.showsRing)
    }

    @Test func aSelectedItemGetsACheckmarkOnTheAccent() {
        let style = TrackerItemStyle(.selected)

        #expect(style.usesAccentFill && style.showsCheckmark)
        #expect(!style.showsRing)
    }

    @Test func aSelectedItemCanAlsoBeHighlighted() {
        let style = TrackerItemStyle([.selected, .highlighted])

        #expect(style.usesAccentFill && style.showsCheckmark && style.showsRing)
    }
}
