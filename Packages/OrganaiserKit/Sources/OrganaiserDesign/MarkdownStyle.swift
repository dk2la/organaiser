import SwiftUI

/// A kind of Markdown block, as the design layer styles it.
public enum MarkdownElement: Hashable, Sendable {
    case paragraph
    /// A heading; `level` is the number of `#` marks, 1 to 6.
    case heading(level: Int)
    case listItem
    case quote
    case code
}

/// How one kind of Markdown block is set: plain data, testable without rendering.
public struct MarkdownTextStyle: Hashable, Sendable {
    public var font: FontSpec
    public var color: ColorRole
    public var isItalic: Bool

    public init(font: FontSpec, color: ColorRole, isItalic: Bool = false) {
        self.font = font
        self.color = color
        self.isItalic = isItalic
    }
}

/// How Markdown is rendered, such as a Task's description (prototype `.md`): body text with roomy lines, bold headings
/// that shrink with their level, quotes in secondary text beside a bar, code in monospace on the surface color.
public enum MarkdownStyle {
    public static func text(for element: MarkdownElement) -> MarkdownTextStyle {
        switch element {
        case .paragraph, .listItem:
            MarkdownTextStyle(font: TextRole.body.spec, color: .text)
        case .heading(let level):
            MarkdownTextStyle(font: FontSpec(textStyle: headingTextStyle(level), weight: .bold), color: .text)
        case .quote:
            MarkdownTextStyle(font: TextRole.body.spec, color: .textSecondary, isItalic: true)
        case .code:
            MarkdownTextStyle(font: TextRole.code.spec, color: .text)
        }
    }

    /// Space between blocks.
    public static let blockSpacing = Spacing.medium
    /// Extra space between the lines of a block (the prototype's 1.6 line height).
    public static let lineSpacing = Spacing.xSmall
    /// Indent per nesting level of a list.
    public static let listIndent = Spacing.xLarge
    /// The bar beside a quote.
    public static let quoteBar = ColorRole.separator
    /// The quote bar's width.
    public static let quoteBarWidth: CGFloat = 3
    /// How far a quote's text sits from its bar.
    public static let quoteInset = Spacing.mediumPlus
    /// The background of a code block.
    public static let codeBackground = ColorRole.surface
    public static let codeRadius = Radius.small

    /// Prototype h1 20 pt and h2 16 pt over 14 pt text: title 2 and title 3; deeper levels are headlines.
    private static func headingTextStyle(_ level: Int) -> Font.TextStyle {
        switch level {
        case ...1: .title2
        case 2: .title3
        default: .headline
        }
    }
}
