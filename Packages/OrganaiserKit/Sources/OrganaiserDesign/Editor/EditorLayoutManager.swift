import OrganaiserCore
import SwiftUI

/// Lays the text out as the prototype does: the marks of Markdown take no room, and every line has the height and the
/// space around it that its kind of block has.
final class EditorLayoutManager: NSLayoutManager, NSLayoutManagerDelegate {
    private let page: EditorPage

    init(page: EditorPage) {
        self.page = page
        super.init()
        delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Made in code only") }

    private func hiddenMark(at place: Int) -> HiddenMark? {
        guard let textStorage, place < textStorage.length else { return nil }
        let value = textStorage.attribute(.hiddenMark, at: place, effectiveRange: nil) as? Int
        return value.flatMap(HiddenMark.init(rawValue:))
    }

    // MARK: Marks

    // The marks become control characters. As null glyphs they would belong to the line above when they start one.
    // swiftlint:disable:next function_parameter_count
    func layoutManager(
        _ layoutManager: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
        properties: UnsafePointer<NSLayoutManager.GlyphProperty>, characterIndexes: UnsafePointer<Int>,
        font: PlatformFont, forGlyphRange range: NSRange
    ) -> Int {
        guard let textStorage else { return 0 }
        var changed: [NSLayoutManager.GlyphProperty] = []
        var index = 0
        while index < range.length {
            var run = NSRange()
            let isHidden = textStorage.attribute(
                .hiddenMark, at: characterIndexes[index], effectiveRange: &run) != nil
            repeat {
                if isHidden {
                    if changed.isEmpty { changed += UnsafeBufferPointer(start: properties, count: range.length) }
                    changed[index] = .controlCharacter
                }
                index += 1
            } while index < range.length && NSLocationInRange(characterIndexes[index], run)
        }
        guard !changed.isEmpty else { return 0 }
        setGlyphs(glyphs, properties: changed, characterIndexes: characterIndexes, font: font, forGlyphRange: range)
        return range.length
    }

    func layoutManager(
        _ layoutManager: NSLayoutManager, shouldUse action: NSLayoutManager.ControlCharacterAction,
        forControlCharacterAt place: Int
    ) -> NSLayoutManager.ControlCharacterAction {
        switch hiddenMark(at: place) {
        case .gone: .zeroAdvancement
        case .margin: .whitespace
        case nil: action
        }
    }

    // swiftlint:disable:next function_parameter_count
    func layoutManager(
        _ layoutManager: NSLayoutManager, boundingBoxForControlGlyphAt glyph: Int, for container: NSTextContainer,
        proposedLineFragment: CGRect, glyphPosition: CGPoint, characterIndex: Int
    ) -> CGRect {
        CGRect(origin: glyphPosition, size: CGSize(width: HiddenMark.marginWidth, height: 1))
    }

    /// Not within the address of a link, which nobody sees.
    func layoutManager(
        _ layoutManager: NSLayoutManager, shouldBreakLineByWordBeforeCharacterAt place: Int
    ) -> Bool {
        place == 0 || hiddenMark(at: place) == nil || hiddenMark(at: place - 1) == nil
    }

    // MARK: Lines

    // swiftlint:disable:next function_parameter_count
    func layoutManager(
        _ layoutManager: NSLayoutManager, shouldSetLineFragmentRect rect: UnsafeMutablePointer<CGRect>,
        lineFragmentUsedRect used: UnsafeMutablePointer<CGRect>, baselineOffset: UnsafeMutablePointer<CGFloat>,
        in container: NSTextContainer, forGlyphRange glyphs: NSRange
    ) -> Bool {
        let characters = characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let index = page.document.line(at: characters.location)
        let (place, line) = (page.document.lines[index], page.line(index))
        let top = characters.location <= place.start ? line.top : 0
        let bottom = NSMaxRange(characters) >= place.next ? line.bottom : 0
        rect.pointee.size.height = top + line.style.lineHeight + bottom
        (used.pointee.origin.y, used.pointee.size.height) = (rect.pointee.minY, rect.pointee.height)
        let baseline = page.measures.onPixel(rect.pointee.minY + top + line.baseline)
        baselineOffset.pointee = baseline - rect.pointee.minY
        return true
    }

    /// The empty line at the end, which has no glyphs and is not asked about above.
    override func setExtraLineFragmentRect(
        _ rect: CGRect, usedRect: CGRect, textContainer container: NSTextContainer
    ) {
        let line = page.line(page.document.lines.count - 1)
        var (rect, used) = (rect, usedRect)
        rect.size.height = line.top + line.style.lineHeight + line.bottom
        used = CGRect(x: line.indent, y: rect.minY, width: used.width, height: rect.height)
        super.setExtraLineFragmentRect(rect, usedRect: used, textContainer: container)
    }

    // MARK: Drawing

    /// With the lines through what is done on top, as in browsers.
    override func drawGlyphs(forGlyphRange glyphs: NSRange, at origin: CGPoint) {
        super.drawGlyphs(forGlyphRange: glyphs, at: origin)
        let document = page.document
        for index in lines(of: glyphs) {
            let line = document.lines[index]
            let style = page.style(ofLine: index)
            if line.isDone, !style.font.isCode {
                strike(line.content, style.font, color: style.color)
            } else {
                for span in line.spans where span.kind == .strikethrough {
                    let start = line.start + span.content.lowerBound
                    strike(start..<(start + span.content.count), style.font, color: style.color)
                }
            }
        }
        #if canImport(UIKit)
        drawing.drawMarks(lines(of: glyphs))
        #endif
    }

    /// The lines that some glyphs are in.
    func lines(of glyphs: NSRange) -> ClosedRange<Int> {
        let characters = characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        return page.document.line(at: characters.location)...page.document.line(at: NSMaxRange(characters))
    }

    #if canImport(UIKit)
    // The text view of the iPhone draws in tiles of its own, so what the one of the Mac draws around the letters is
    // drawn with them here.

    override func drawBackground(forGlyphRange glyphs: NSRange, at origin: CGPoint) {
        drawing.drawBackground(lines(of: glyphs))
        super.drawBackground(forGlyphRange: glyphs, at: origin)
    }

    private var drawing: EditorDrawing {
        EditorDrawing(page: page, layout: self, width: textContainers.first?.size.width ?? 0)
    }
    #endif

    /// As high and as thick as a browser makes it for this font.
    private func strike(_ range: Range<Int>, _ font: EditorFont, color: ColorRole) {
        let all = glyphRange(forCharacterRange: NSRange(range), actualCharacterRange: nil)
        guard let container = textContainers.first, let textStorage, all.length > 0 else { return }
        EditorStyling.color(color).setFill()
        enumerateLineFragments(forGlyphRange: all) { row, _, _, rowGlyphs, _ in
            var part = NSIntersectionRange(rowGlyphs, all)
            // Not through the space at which the row was broken.
            while part.length > 0, textStorage.mutableString.character(
                at: self.characterIndexForGlyph(at: NSMaxRange(part) - 1)).isBlank { part.length -= 1 }
            guard part.length > 0 else { return }
            let sides = self.boundingRect(forGlyphRange: part, in: container)
            let baseline = row.minY + self.location(forGlyphAt: part.location).y
            let thickness = max(1, (font.size / 10 * 2).rounded() / 2)
            let top = ((baseline - font.ascent / 3 - thickness / 2) * 2).rounded(.down) / 2
            CGRect(x: sides.minX, y: top, width: sides.width, height: thickness).fill()
        }
    }

    /// The whole of a line, which may have several rows. Its layout must be done.
    func rect(ofLine index: Int) -> CGRect {
        let line = page.document.lines[index]
        guard line.next > line.start, line.next <= textStorage?.length ?? 0 else { return extraLineFragmentRect }
        let first = lineFragmentRect(forGlyphAt: glyphIndexForCharacter(at: line.start), effectiveRange: nil)
        let last = lineFragmentRect(forGlyphAt: glyphIndexForCharacter(at: line.next - 1), effectiveRange: nil)
        return first.union(last)
    }

    /// Where the cursor stands in a row of a line: as high as the letters, not as the row with the space around it.
    func cursor(inRow row: CGRect, ofLine index: Int) -> (top: CGFloat, height: CGFloat) {
        let (line, isFirstRow) = (page.line(index), row.minY < rect(ofLine: index).minY + 1)
        let baseline = page.measures.onPixel(row.minY + (isFirstRow ? line.top : 0) + line.baseline)
        let font = line.style.font
        return (baseline - font.ascent, font.ascent + font.descent)
    }
}
