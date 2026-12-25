#if canImport(AppKit)
import AppKit
import OrganaiserCore

/// How the editor sets the text of a line: the numbers of the redesign prototype (`#ed`, `.b.title`, `.b.h1` and so
/// on), whose CSS pixels are points. Plain data.
struct EditorLineStyle: Hashable {
    var font = EditorFont(size: 15.5)
    var lineHeight: CGFloat = 15.5 * 1.62
    var tracking: CGFloat = 0
    /// Inside the block, above and below its text.
    var top: CGFloat = 2
    var bottom: CGFloat = 2
    var color = ColorRole.text

    static let body = EditorLineStyle()
    static let title = EditorLineStyle(
        font: EditorFont(size: 27, weight: 650), lineHeight: 27 * 1.25, tracking: 27 * -0.015, bottom: 10)
    static let heading = EditorLineStyle(font: EditorFont(size: 20, weight: 650), lineHeight: 20 * 1.62, top: 16)
    static let subheading = EditorLineStyle(font: EditorFont(size: 17, weight: 650), lineHeight: 17 * 1.62, top: 12)
    /// The prototype has two headings; the deeper ones of Markdown are as large as text.
    static let smallHeading = EditorLineStyle(font: EditorFont(size: 15.5, weight: 650), top: 12)
    static let code = EditorLineStyle(
        font: EditorFont(size: 13.5, isCode: true), lineHeight: 13.5 * 1.6, top: 0, bottom: 0)

    init(
        font: EditorFont = EditorFont(size: 15.5), lineHeight: CGFloat = 15.5 * 1.62, tracking: CGFloat = 0,
        top: CGFloat = 2, bottom: CGFloat = 2, color: ColorRole = .text
    ) {
        // Browsers count in parts of a pixel, which adds up over a page.
        (self.font, self.lineHeight, self.tracking) = (font, (lineHeight * 128).rounded(.down) / 128, tracking)
        (self.top, self.bottom, self.color) = (top, bottom, color)
    }

    init(_ line: MarkdownLine) {
        self = switch line.kind {
        case .title: .title
        case .heading(level: 1): .heading
        case .heading(level: 2): .subheading
        case .heading: .smallHeading
        case .code, .fence: .code
        default: .body
        }
        if line.quoteDepth > 0, !font.isCode { color = .textSecondary }
        if line.isDone { color = .textTertiary }
    }
}

/// Where the text of one line stands in its block.
struct EditorLine: Hashable {
    var style: EditorLineStyle
    /// Where the block starts, behind the bars of quotes and the lists that it is in.
    var edge: CGFloat
    /// Where its text starts and how far from the right side it ends.
    var indent: CGFloat
    var trailing: CGFloat = 0

    /// Above and below the first and the last row of the line.
    var top: CGFloat { style.top }
    var bottom: CGFloat { style.bottom }

    /// `.b.ul`, `.b.ol` and `.b.todo`.
    static let listIndent: CGFloat = 26
    /// `.b.quote`: the bar and the space behind it.
    static let quoteIndent: CGFloat = 17
    /// `.b.code`.
    static let codeInset = NSSize(width: 12, height: 8)

    init(_ index: Int, in document: MarkdownDocument) {
        let line = document.lines[index]
        style = EditorLineStyle(line)
        edge = CGFloat(line.quoteDepth) * Self.quoteIndent + CGFloat(line.level) * Self.listIndent
        indent = edge + (line.kind.isListItem ? Self.listIndent : 0)
        guard style.font.isCode else { return }
        (indent, trailing) = (edge + Self.codeInset.width, Self.codeInset.width)
        let next = index + 1 < document.lines.count ? document.lines[index + 1].kind : .text
        let isLastOfBlock = next != .code && next != .fence(opens: false)
        guard case .fence(let opens) = line.kind else {
            if isLastOfBlock { style.bottom = Self.codeInset.height }
            return
        }
        if document.isReachable(index) {
            // An empty block: its backticks have the line where the code will be.
            style.top = Self.codeInset.height
            if isLastOfBlock { style.bottom = Self.codeInset.height }
        } else {
            // The backticks are not shown; they give the block its space above and below the code.
            style.lineHeight = Self.codeInset.height
            assert(opens || next != .code)
        }
    }

    /// Where the letters stand in a row, from its top.
    var baseline: CGFloat {
        // Half of what is left of the row goes above the letters, in whole pixels of the screen as in browsers.
        (style.lineHeight - style.font.ascent - style.font.descent).rounded(.down) / 2 + style.font.ascent
    }
}

/// A font of the editor. `weight` is the one of CSS, for which the system has no names.
struct EditorFont: Hashable {
    var size: CGFloat
    var weight = 400
    var isCode = false
    var isItalic = false

    /// `<strong>` is bolder than what is around it.
    var bolder: EditorFont {
        EditorFont(size: size, weight: weight < 550 ? 700 : 900, isCode: isCode, isItalic: isItalic)
    }
    /// `#ed code`
    var inlineCode: EditorFont { EditorFont(size: size * 0.88, weight: weight, isCode: true, isItalic: isItalic) }

    /// Text is laid out and drawn on the main thread only, which the layout manager of the system does not say.
    nonisolated(unsafe) private static var made: [EditorFont: NSFont] = [:]

    var platformFont: NSFont {
        if let font = Self.made[self] { return font }
        let font = isCode ? codeFont : textFont
        Self.made[self] = font
        return font
    }

    private var textFont: NSFont {
        let font = MacType.font(size: size, cssWeight: weight)
        guard isItalic else { return font }
        return NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(.italic), size: size) ?? font
    }

    /// The prototype asks for `ui-monospace, Menlo`; browsers but Safari know only the second.
    private var codeFont: NSFont {
        let isBold = weight >= 600
        let name = switch (isBold, isItalic) {
        case (false, false): "Menlo-Regular"
        case (true, false): "Menlo-Bold"
        case (false, true): "Menlo-Italic"
        case (true, true): "Menlo-BoldItalic"
        }
        return NSFont(name: name, size: size)
            ?? .monospacedSystemFont(ofSize: size, weight: isBold ? .bold : .regular)
    }

    /// Above and below the line that letters stand on, rounded to the pixels of the screen as browsers do.
    var ascent: CGFloat { (platformFont.ascender * 2).rounded() / 2 }
    var descent: CGFloat { (-platformFont.descender * 2).rounded() / 2 }
}
#endif
