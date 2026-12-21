import CoreGraphics
import OrganaiserDesign
import Testing

/// A small fixed set of spacings and corner radii, taken from the prototype.
struct SpacingTests {
    @Test func spacingsGrowFromSmallestToLargest() {
        #expect(Spacing.scale == Spacing.scale.sorted())
        #expect(Set(Spacing.scale).count == Spacing.scale.count)
    }

    @Test func spacingsMatchThePrototype() {
        #expect(Spacing.scale == [2, 4, 6, 8, 10, 12, 14, 16, 24])
    }

    @Test func cornerRadiiMatchThePrototype() {
        // Prototype: .blk 5, .btn 7, .card 8, .colb and .pcard 10, .sheet 14.
        #expect(Radius.small == 5)
        #expect(Radius.control == 7)
        #expect(Radius.card == 8)
        #expect(Radius.large == 10)
        #expect(Radius.sheet == 14)
    }
}
