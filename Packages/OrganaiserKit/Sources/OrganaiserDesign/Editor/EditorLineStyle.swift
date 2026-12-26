import OrganaiserCore
import SwiftUI

/// How the editor sets the text of a line, by the rules of the redesign prototype (`#ed`, `.b.title`, `.b.h1` and so
/// on). Plain data.
struct EditorLineStyle: Hashable {
    var font: EditorFont
    var lineHeight: CGFloat
    var tracking: CGFloat
    /// Inside the block, above and below its text.
    var top: CGFloat
    var bottom: CGFloat
    var color = ColorRole.text

    init(font: EditorFont, lineHeight: CGFloat, tracking: CGFloat = 0, top: CGFloat, bottom: CGFloat) {
        // Browsers count in parts of a pixel, which adds up over a page.
        (self.font, self.lineHeight, self.tracking) = (font, (lineHeight * 128).rounded(.down) / 128, tracking)
        (self.top, self.bottom) = (top, bottom)
    }

    init(_ line: MarkdownLine, _ measures: EditorMeasures) {
        self = switch line.kind {
        case .title: measures.titleStyle
        case .heading(level: 1): measures.headingStyle
        case .heading(level: 2): measures.subheadingStyle
        case .heading: measures.smallHeadingStyle
        case .code, .fence: measures.codeStyle
        default: measures.textStyle
        }
        if line.quoteDepth > 0, !font.isCode { color = .textSecondary }
        if line.isDone { color = .textTertiary }
    }
}

extension EditorMeasures {
    private func style(
        _ size: CGFloat, weight: Int = 400, tracking: CGFloat = 0, top: CGFloat = 2, bottom: CGFloat = 2,
        lineHeight: CGFloat? = nil
    ) -> EditorLineStyle {
        EditorLineStyle(
            font: EditorFont(size: size, weight: weight), lineHeight: size * (lineHeight ?? self.lineHeight),
            tracking: size * tracking, top: top * scale, bottom: bottom * scale)
    }

    var textStyle: EditorLineStyle { style(text) }
    var titleStyle: EditorLineStyle {
        style(title, weight: 650, tracking: -0.015, bottom: 10, lineHeight: titleLineHeight)
    }
    var headingStyle: EditorLineStyle { style(heading, weight: 650, top: 16) }
    var subheadingStyle: EditorLineStyle { style(subheading, weight: 650, top: 12) }
    /// The prototype has two headings; the deeper ones of Markdown are as large as text.
    var smallHeadingStyle: EditorLineStyle { style(text, weight: 650, top: 12) }
    var codeStyle: EditorLineStyle {
        EditorLineStyle(
            font: EditorFont(size: code, isCode: true), lineHeight: code * codeLineHeight, top: 0, bottom: 0)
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

    init(_ index: Int, in document: MarkdownDocument, _ measures: EditorMeasures) {
        let line = document.lines[index]
        style = EditorLineStyle(line, measures)
        edge = CGFloat(line.quoteDepth) * measures.quoteIndent + CGFloat(line.level) * measures.listIndent
        indent = edge + (line.kind.isListItem ? measures.listIndent : 0)
        guard style.font.isCode else { return }
        let inset = measures.codeInset
        (indent, trailing) = (edge + inset.width, inset.width)
        let next = index + 1 < document.lines.count ? document.lines[index + 1].kind : .text
        let isLastOfBlock = next != .code && next != .fence(opens: false)
        guard case .fence(let opens) = line.kind else {
            if isLastOfBlock { style.bottom = inset.height }
            return
        }
        if document.isReachable(index) {
            // An empty block: its backticks have the line where the code will be.
            style.top = inset.height
            if isLastOfBlock { style.bottom = inset.height }
        } else {
            // The backticks are not shown; they give the block its space above and below the code.
            style.lineHeight = inset.height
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
    nonisolated(unsafe) private static var made: [EditorFont: PlatformFont] = [:]

    var platformFont: PlatformFont {
        if let font = Self.made[self] { return font }
        let font = isCode ? codeFont : textFont
        Self.made[self] = font
        return font
    }

    /// Above and below the line that letters stand on, rounded to the pixels of the screen as browsers do.
    var ascent: CGFloat { (platformFont.ascender * 2).rounded() / 2 }
    var descent: CGFloat { (-platformFont.descender * 2).rounded() / 2 }

    #if canImport(AppKit)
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
    #else
    private var textFont: UIFont { italic(.systemFont(ofSize: size, weight: Self.systemWeight(weight))) }

    /// That of `TextRole.code`.
    private var codeFont: UIFont { italic(.monospacedSystemFont(ofSize: size, weight: Self.systemWeight(weight))) }

    private func italic(_ font: UIFont) -> UIFont {
        guard isItalic else { return font }
        let traits = font.fontDescriptor.symbolicTraits.union(.traitItalic)
        return font.fontDescriptor.withSymbolicTraits(traits).map { UIFont(descriptor: $0, size: size) } ?? font
    }

    /// Between the weights that the system names, as `font-weight: 650` is.
    static func systemWeight(_ weight: Int) -> UIFont.Weight {
        let named: [(css: Int, system: UIFont.Weight)] = [
            (400, .regular), (500, .medium), (600, .semibold), (700, .bold), (800, .heavy), (900, .black)
        ]
        guard let above = named.first(where: { $0.css >= weight }) else { return .black }
        guard let below = named.last(where: { $0.css <= weight }) else { return .regular }
        guard above.css > below.css else { return above.system }
        let part = CGFloat(weight - below.css) / CGFloat(above.css - below.css)
        let (low, high) = (below.system.rawValue, above.system.rawValue)
        return UIFont.Weight(rawValue: low + (high - low) * part)
    }
    #endif
}
