import CoreGraphics

/// How large the text of the editor and the spaces in it are. On the Mac these are the numbers of the redesign
/// prototype (`#ed`), whose CSS pixels are points. The iPhone has the text styles of the system instead, which follow
/// Dynamic Type, and the prototype's proportions around them. Plain data.
struct EditorMeasures: Hashable {
    var title: CGFloat = 27
    var heading: CGFloat = 20
    var subheading: CGFloat = 17
    var text: CGFloat = 15.5
    var code: CGFloat = 13.5

    /// How high a line is for the size of its text.
    var lineHeight: CGFloat = 1.62
    var titleLineHeight: CGFloat = 1.25
    var codeLineHeight: CGFloat = 1.6

    /// How much larger than in the prototype spaces, bullets and checkboxes are.
    var scale: CGFloat = 1
    /// Of the screen, in one point.
    var pixels: CGFloat = 2

    static let mac = EditorMeasures()

    /// `.b.ul`, `.b.ol` and `.b.todo`.
    var listIndent: CGFloat { 26 * scale }
    /// `.b.quote`: the bar and the space behind it.
    var quoteIndent: CGFloat { 17 * scale }
    /// `.b.code`.
    var codeInset: CGSize { CGSize(width: 12 * scale, height: 8 * scale) }
    /// `.b.todo::before`: 15 points with a border of 1.5 around them.
    var checkbox: CGFloat { onPixel(18 * scale) }
    /// Its top, below the top of the line. A browser puts its middle 1.45 points below that of the text.
    var checkboxTop: CGFloat {
        guard scale != 1 else { return 7 }
        return onPixel((2 + 1.45) * scale + (text * lineHeight - checkbox) / 2)
    }

    /// The nearest place between two pixels of the screen; elsewhere letters and lines get blurred.
    func onPixel(_ place: CGFloat) -> CGFloat { (place * pixels).rounded() / pixels }
}

#if canImport(UIKit)
import UIKit

extension EditorMeasures {
    /// The sizes that the user has set in the system. Text grows as far as they go; the space beside it does not,
    /// because the screen stays as narrow as it is.
    init(_ traits: UITraitCollection) {
        func size(_ style: UIFont.TextStyle) -> CGFloat {
            UIFont.preferredFont(forTextStyle: style, compatibleWith: traits).pointSize
        }
        (title, heading, subheading) = (size(.title1), size(.title2), size(.title3))
        // The prototype's code is as much smaller than its text as this style is.
        (text, code) = (size(.body), size(.subheadline))
        scale = min(max(text / EditorMeasures.mac.text, 1), 1.8)
        if traits.preferredContentSizeCategory.isAccessibilityCategory {
            (lineHeight, titleLineHeight, codeLineHeight) = (1.35, 1.2, 1.35)
        }
        if traits.displayScale > 0 { pixels = traits.displayScale }
    }
}
#endif
