import OrganaiserCore
import SwiftUI

/// Draws what stands for the marks that are not shown: bullets, numbers, checkboxes, the bars of quotes and what is
/// behind code. The layout must be done. On the main thread only, as the layout of text.
struct EditorDrawing {
    let page: EditorPage
    let layout: EditorLayoutManager
    let width: CGFloat

    private var document: MarkdownDocument { page.document }
    private var measures: EditorMeasures { page.measures }

    /// What is behind the letters and a selection.
    func drawBackground(_ indices: ClosedRange<Int>) {
        for index in indices {
            // Once for the whole block, at the first line of it that is to be drawn.
            if let block = document.codeBlock(at: index), index == max(block.opening, indices.lowerBound) {
                drawCode(from: block.opening, to: block.closing ?? block.content.last ?? block.opening)
            }
            for span in document.lines[index].spans where span.kind == .code { drawInlineCode(span, of: index) }
        }
    }

    /// What is beside the letters: a selection must not cover it.
    func drawMarks(_ indices: ClosedRange<Int>) {
        for index in indices {
            drawQuoteBars(of: index)
            drawStart(of: index)
        }
    }

    /// What stands for the marks before the text of a line.
    private func drawStart(of index: Int) {
        switch document.lines[index].kind {
        case .bullet: drawMark("•", at: 9 * measures.scale, of: index)
        case .numbered(let number, let delimiter): drawNumber("\(number)\(delimiter)", of: index)
        case .checkbox(let isDone): drawCheckbox(isDone: isDone, in: checkbox(of: index))
        case .rule: drawRule(of: index)
        default: break
        }
    }

    /// Where the letters of the first row of a line stand.
    func baseline(of index: Int) -> CGFloat {
        let line = page.line(index)
        return measures.onPixel(layout.rect(ofLine: index).minY + line.top + line.baseline)
    }

    /// Text that is not in the Note, such as a placeholder.
    func draw(_ text: String, x place: CGFloat, of index: Int, color: ColorRole) {
        let style = page.style(ofLine: index)
        let string = NSAttributedString(string: text, attributes: [
            .font: style.font.platformFont, .foregroundColor: EditorStyling.color(color), .tracking: style.tracking
        ])
        let baseline = CGRect(x: place, y: baseline(of: index), width: 0, height: 0)
        #if canImport(AppKit)
        string.draw(with: baseline, options: [])
        #else
        string.draw(with: baseline, options: [], context: nil)
        #endif
    }

    // MARK: Lists

    /// `.b.ul::before`
    private func drawMark(_ mark: String, at place: CGFloat, of index: Int) {
        draw(mark, x: page.line(index).edge + place, of: index, color: .textSecondary)
    }

    /// `.b.ol::before`; a long number starts further left instead of running into the text.
    private func drawNumber(_ number: String, of index: Int) {
        let font = measures.textStyle.font.platformFont
        let width = (number as NSString).size(withAttributes: [.font: font]).width
        drawMark(number, at: max(0, min(4 * measures.scale, measures.listIndent - 1 - width)), of: index)
    }

    /// `.b.todo::before`
    func checkbox(of index: Int) -> CGRect {
        let top = measures.onPixel(layout.rect(ofLine: index).minY + measures.checkboxTop)
        let left = measures.onPixel(page.line(index).edge + 2 * measures.scale)
        return CGRect(x: left, y: top, width: measures.checkbox, height: measures.checkbox)
    }

    private func drawCheckbox(isDone: Bool, in box: CGRect) {
        let scale = box.width / 18
        guard isDone else {
            let border = PlatformBezierPath(
                rounded: box.insetBy(dx: 0.75 * scale, dy: 0.75 * scale), radius: 3.25 * scale)
            border.lineWidth = 1.5 * scale
            EditorStyling.color(.textTertiary).setStroke()
            return border.stroke()
        }
        EditorStyling.color(.accent).setFill()
        PlatformBezierPath(rounded: box, radius: 4 * scale).fill()
        // `.b.todo.done::after`: the right and the lower edge of a box of 6 by 10 points, turned by 42 degrees.
        let turn = CGAffineTransform(translationX: box.minX + 8 * scale, y: box.minY + 7 * scale)
            .rotated(by: 42 * .pi / 180).scaledBy(x: scale, y: scale)
        let tick = CGMutablePath()
        tick.addRect(CGRect(x: 1, y: -5, width: 2, height: 10), transform: turn)
        tick.addRect(CGRect(x: -3, y: 3, width: 4, height: 2), transform: turn)
        EditorStyling.color(.background).setFill()
        PlatformBezierPath(cgPath: tick).fill()
    }

    // MARK: Quotes, code and separators

    /// `.b.quote`, one bar for each quote that the line is in.
    private func drawQuoteBars(of index: Int) {
        let depth = document.lines[index].quoteDepth
        guard depth > 0 else { return }
        let rect = layout.rect(ofLine: index)
        let (top, bottom) = (measures.onPixel(rect.minY), measures.onPixel(rect.maxY))
        EditorStyling.color(.separator).setFill()
        for bar in 0..<depth {
            CGRect(x: CGFloat(bar) * measures.quoteIndent, y: top, width: 3, height: bottom - top).fill()
        }
    }

    /// `.b.code`
    private func drawCode(from first: Int, to last: Int) {
        let edge = page.line(first).edge
        let rect = layout.rect(ofLine: first).union(layout.rect(ofLine: last))
        let (top, bottom) = (measures.onPixel(rect.minY), measures.onPixel(rect.maxY))
        EditorStyling.color(.trackerHover).setFill()
        let box = CGRect(x: edge, y: top, width: max(0, width - edge), height: bottom - top)
        PlatformBezierPath(rounded: box, radius: 6 * measures.scale).fill()
    }

    /// `#ed code`: one point above and below the letters, and the margin beside them.
    private func drawInlineCode(_ span: InlineSpan, of index: Int) {
        let line = document.lines[index]
        let place = NSRange(location: line.start + span.range.lowerBound, length: span.range.count)
        let glyphs = layout.glyphRange(forCharacterRange: place, actualCharacterRange: nil)
        guard let container = layout.textContainers.first, glyphs.length > 0 else { return }
        let font = page.style(ofLine: index).font.inlineCode
        EditorStyling.color(.trackerHighlight).setFill()
        layout.enumerateLineFragments(forGlyphRange: glyphs) { row, _, _, rowGlyphs, _ in
            let part = NSIntersectionRange(rowGlyphs, glyphs)
            guard part.length > 0 else { return }
            let sides = layout.boundingRect(forGlyphRange: part, in: container)
            let baseline = row.minY + layout.location(forGlyphAt: part.location).y
            let box = CGRect(
                x: sides.minX, y: baseline - font.ascent - 1, width: sides.width,
                height: font.ascent + font.descent + 2)
            PlatformBezierPath(rounded: box, radius: 4).fill()
        }
    }

    private func drawRule(of index: Int) {
        let (rect, edge) = (layout.rect(ofLine: index), page.line(index).edge)
        EditorStyling.color(.separator).setFill()
        let middle = measures.onPixel(rect.midY)
        CGRect(x: edge, y: middle, width: max(0, width - edge), height: 1).fill()
    }
}
