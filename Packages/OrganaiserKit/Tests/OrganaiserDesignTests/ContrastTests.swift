import OrganaiserDesign
import Testing

/// WCAG 2 contrast between plain colors, used to keep Event text readable on any calendar color.
struct ContrastTests {
    private let white = ColorValue(red: 1, green: 1, blue: 1, opacity: 1)
    private let black = ColorValue(red: 0, green: 0, blue: 0, opacity: 1)

    @Test func blackOnWhiteIsTwentyOneToOne() {
        #expect(abs(black.contrastRatio(with: white) - 21) < 0.001)
        #expect(abs(white.contrastRatio(with: black) - 21) < 0.001)
    }

    @Test func midGrayOnWhiteMatchesTheWCAGWorkedValue() {
        // #777777 on white is 4.48:1, the classic "just under AA" gray.
        let gray = ColorValue(red: 0x77 / 255.0, green: 0x77 / 255.0, blue: 0x77 / 255.0, opacity: 1)
        #expect(abs(gray.contrastRatio(with: white) - 4.48) < 0.01)
    }

    @Test func aTranslucentColorIsMixedIntoWhatIsBehindIt() {
        let halfBlack = ColorValue(red: 0, green: 0, blue: 0, opacity: 0.5)
        let mixed = halfBlack.composited(over: white)
        #expect(mixed == ColorValue(red: 0.5, green: 0.5, blue: 0.5, opacity: 1))
    }
}
