import OrganaiserCore
import OrganaiserDesign
import Testing

/// Priority in the Tracker: one, two or three filled bars, a filled square with an exclamation mark for
/// Urgent, three dashes for none. The shape alone tells them apart.
struct PriorityGlyphTests {
    @Test(arguments: [
        (Priority.low, PriorityGlyph.low, 1, "Low priority"),
        (.medium, .medium, 2, "Medium priority"),
        (.high, .high, 3, "High priority")
    ])
    func eachPriorityFillsItsBars(priority: Priority, glyph: PriorityGlyph, bars: Int, name: String) {
        #expect(PriorityGlyph(priority) == glyph)
        #expect(glyph.shape == .bars(filled: bars))
        #expect(glyph.color == .trackerPriority)
        #expect(glyph.name == name)
    }

    @Test func urgentIsAFilledSquareInItsOwnColor() {
        #expect(PriorityGlyph(.urgent) == .urgent)
        #expect(PriorityGlyph.urgent.shape == .exclamationMark)
        #expect(PriorityGlyph.urgent.color == .trackerPriorityUrgent)
        #expect(PriorityGlyph.urgent.name == "Urgent priority")
    }

    @Test func aTaskWithoutPriorityGetsDashes() {
        #expect(PriorityGlyph(nil) == .noPriority)
        #expect(PriorityGlyph.noPriority.shape == .dashes)
        #expect(PriorityGlyph.noPriority.name == "No priority")
    }
}
