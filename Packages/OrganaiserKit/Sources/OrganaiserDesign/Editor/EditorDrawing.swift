#if canImport(AppKit)
import AppKit
import OrganaiserCore

/// Draws what stands for the marks that are not shown: bullets, numbers, checkboxes, the bars of quotes and what is
/// behind code. The layout must be done.
@MainActor
struct EditorDrawing {
    let document: MarkdownDocument
    let layout: EditorLayoutManager
    let width: CGFloat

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
        case .bullet: drawMark("•", at: 9, of: index)
        case .numbered(let number, let delimiter): drawNumber("\(number)\(delimiter)", of: index)
        case .checkbox(let isDone): drawCheckbox(isDone: isDone, in: checkbox(of: index))
        case .rule: drawRule(of: index)
        default: break
        }
    }

    /// Where the letters of the first row of a line stand.
    func baseline(of index: Int) -> CGFloat {
        let line = EditorLine(index, in: document)
        return EditorLayoutManager.onPixel(layout.rect(ofLine: index).minY + line.top + line.baseline)
    }

    /// Text that is not in the Note, such as a placeholder.
    func draw(_ text: String, x place: CGFloat, of index: Int, color: ColorRole) {
        let style = EditorLineStyle(document.lines[index])
        let string = NSAttributedString(string: text, attributes: [
            .font: style.font.platformFont, .foregroundColor: EditorStyling.color(color), .tracking: style.tracking
        ])
        string.draw(with: NSRect(x: place, y: baseline(of: index), width: 0, height: 0), options: [])
    }

    // MARK: Lists

    /// `.b.ul::before`
    private func drawMark(_ mark: String, at place: CGFloat, of index: Int) {
        draw(mark, x: EditorLine(index, in: document).edge + place, of: index, color: .textSecondary)
    }

    /// `.b.ol::before`; a long number starts further left instead of running into the text.
    private func drawNumber(_ number: String, of index: Int) {
        let font = EditorLineStyle.body.font.platformFont
        let width = (number as NSString).size(withAttributes: [.font: font]).width
        drawMark(number, at: max(0, min(4, EditorLine.listIndent - 1 - width)), of: index)
    }

    /// `.b.todo::before`: 15 points with a border of 1.5 around them.
    func checkbox(of index: Int) -> NSRect {
        let edge = EditorLine(index, in: document).edge
        let top = EditorLayoutManager.onPixel(layout.rect(ofLine: index).minY + 7)
        return NSRect(x: edge + 2, y: top, width: 18, height: 18)
    }

    private func drawCheckbox(isDone: Bool, in box: NSRect) {
        guard isDone else {
            let border = NSBezierPath(roundedRect: box.insetBy(dx: 0.75, dy: 0.75), xRadius: 3.25, yRadius: 3.25)
            border.lineWidth = 1.5
            EditorStyling.color(.textTertiary).setStroke()
            return border.stroke()
        }
        EditorStyling.color(.accent).setFill()
        NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4).fill()
        // `.b.todo.done::after`: the right and the lower edge of a box of 6 by 10 points, turned by 42 degrees.
        let tick = NSBezierPath()
        tick.appendRect(NSRect(x: 1, y: -5, width: 2, height: 10))
        tick.appendRect(NSRect(x: -3, y: 3, width: 4, height: 2))
        var turn = AffineTransform(translationByX: box.minX + 8, byY: box.minY + 7)
        turn.rotate(byDegrees: 42)
        tick.transform(using: turn)
        EditorStyling.color(.background).setFill()
        tick.fill()
    }

    // MARK: Quotes, code and separators

    /// `.b.quote`, one bar for each quote that the line is in.
    private func drawQuoteBars(of index: Int) {
        let depth = document.lines[index].quoteDepth
        guard depth > 0 else { return }
        let rect = layout.rect(ofLine: index)
        let (top, bottom) = (EditorLayoutManager.onPixel(rect.minY), EditorLayoutManager.onPixel(rect.maxY))
        EditorStyling.color(.separator).setFill()
        for bar in 0..<depth {
            NSRect(x: CGFloat(bar) * EditorLine.quoteIndent, y: top, width: 3, height: bottom - top).fill()
        }
    }

    /// `.b.code`
    private func drawCode(from first: Int, to last: Int) {
        let edge = EditorLine(first, in: document).edge
        let rect = layout.rect(ofLine: first).union(layout.rect(ofLine: last))
        let (top, bottom) = (EditorLayoutManager.onPixel(rect.minY), EditorLayoutManager.onPixel(rect.maxY))
        EditorStyling.color(.trackerHover).setFill()
        let box = NSRect(x: edge, y: top, width: max(0, width - edge), height: bottom - top)
        NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()
    }

    /// `#ed code`: one point above and below the letters, and the margin beside them.
    private func drawInlineCode(_ span: InlineSpan, of index: Int) {
        let line = document.lines[index]
        let place = NSRange(location: line.start + span.range.lowerBound, length: span.range.count)
        let glyphs = layout.glyphRange(forCharacterRange: place, actualCharacterRange: nil)
        guard let container = layout.textContainers.first, glyphs.length > 0 else { return }
        let font = EditorLineStyle(line).font.inlineCode
        EditorStyling.color(.trackerHighlight).setFill()
        layout.enumerateLineFragments(forGlyphRange: glyphs) { row, _, _, rowGlyphs, _ in
            let part = NSIntersectionRange(rowGlyphs, glyphs)
            guard part.length > 0 else { return }
            let sides = layout.boundingRect(forGlyphRange: part, in: container)
            let baseline = row.minY + layout.location(forGlyphAt: part.location).y
            let box = NSRect(
                x: sides.minX, y: baseline - font.ascent - 1, width: sides.width,
                height: font.ascent + font.descent + 2)
            NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4).fill()
        }
    }

    private func drawRule(of index: Int) {
        let (rect, edge) = (layout.rect(ofLine: index), EditorLine(index, in: document).edge)
        EditorStyling.color(.separator).setFill()
        let middle = EditorLayoutManager.onPixel(rect.midY)
        NSRect(x: edge, y: middle, width: max(0, width - edge), height: 1).fill()
    }
}
#endif
