import OrganaiserDesign
import SwiftUI
import Testing

/// How a Note's Markdown is set (prototype `.md`: body text, h1 20 pt and h2 16 pt bold over 14 pt text).
struct MarkdownStyleTests {
    @Test func paragraphsAndListItemsArePrimaryBodyText() {
        for element in [MarkdownElement.paragraph, .listItem] {
            let expected = MarkdownTextStyle(font: FontSpec(textStyle: .body), color: .text)
            #expect(MarkdownStyle.text(for: element) == expected)
        }
    }

    @Test(arguments: [(1, Font.TextStyle.title2), (2, .title3), (3, .headline)])
    func headingsAreBoldAndShrinkWithTheirLevel(level: Int, textStyle: Font.TextStyle) {
        let style = MarkdownStyle.text(for: .heading(level: level))

        #expect(style.font == FontSpec(textStyle: textStyle, weight: .bold))
        #expect(style.color == .text)
    }

    @Test(arguments: [4, 5, 6])
    func deepHeadingsLookLikeTheThirdLevel(level: Int) {
        #expect(MarkdownStyle.text(for: .heading(level: level)) == MarkdownStyle.text(for: .heading(level: 3)))
    }

    @Test func quotesAreSecondaryItalicTextBesideASeparatorBar() {
        let style = MarkdownStyle.text(for: .quote)

        #expect(style == MarkdownTextStyle(font: FontSpec(textStyle: .body), color: .textSecondary, isItalic: true))
        #expect(MarkdownStyle.quoteBar == .separator)
    }

    @Test func codeIsMonospaceOnTheSurfaceColor() {
        #expect(MarkdownStyle.text(for: .code).font == TextRole.code.spec)
        #expect(MarkdownStyle.codeBackground == .surface)
        #expect(MarkdownStyle.codeRadius == Radius.small)
    }

    @Test func spacingComesFromTheSpacingScale() {
        for value in [MarkdownStyle.blockSpacing, MarkdownStyle.lineSpacing, MarkdownStyle.listIndent] {
            #expect(Spacing.scale.contains(value))
        }
    }
}
