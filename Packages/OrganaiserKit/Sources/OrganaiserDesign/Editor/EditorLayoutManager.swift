#if canImport(AppKit)
import AppKit
import OrganaiserCore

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
        font: NSFont, forGlyphRange range: NSRange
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
        proposedLineFragment: NSRect, glyphPosition: NSPoint, characterIndex: Int
    ) -> NSRect {
        NSRect(origin: glyphPosition, size: NSSize(width: HiddenMark.marginWidth, height: 1))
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
        _ layoutManager: NSLayoutManager, shouldSetLineFragmentRect rect: UnsafeMutablePointer<NSRect>,
        lineFragmentUsedRect used: UnsafeMutablePointer<NSRect>, baselineOffset: UnsafeMutablePointer<CGFloat>,
        in container: NSTextContainer, forGlyphRange glyphs: NSRange
    ) -> Bool {
        let characters = characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let index = page.document.line(at: characters.location)
        let (place, line) = (page.document.lines[index], EditorLine(index, in: page.document))
        let top = characters.location <= place.start ? line.top : 0
        let bottom = NSMaxRange(characters) >= place.next ? line.bottom : 0
        rect.pointee.size.height = top + line.style.lineHeight + bottom
        (used.pointee.origin.y, used.pointee.size.height) = (rect.pointee.minY, rect.pointee.height)
        baselineOffset.pointee = Self.onPixel(rect.pointee.minY + top + line.baseline) - rect.pointee.minY
        return true
    }

    /// The nearest place between two pixels of the screen; elsewhere letters and lines get blurred.
    static func onPixel(_ place: CGFloat) -> CGFloat { (place * 2).rounded() / 2 }

    /// The empty line at the end, which has no glyphs and is not asked about above.
    override func setExtraLineFragmentRect(
        _ rect: NSRect, usedRect: NSRect, textContainer container: NSTextContainer
    ) {
        let line = EditorLine(page.document.lines.count - 1, in: page.document)
        var (rect, used) = (rect, usedRect)
        rect.size.height = line.top + line.style.lineHeight + line.bottom
        used = NSRect(x: line.indent, y: rect.minY, width: used.width, height: rect.height)
        super.setExtraLineFragmentRect(rect, usedRect: used, textContainer: container)
    }

    // MARK: Drawing

    /// With the lines through what is done on top, as in browsers.
    override func drawGlyphs(forGlyphRange glyphs: NSRange, at origin: NSPoint) {
        super.drawGlyphs(forGlyphRange: glyphs, at: origin)
        let characters = characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let document = page.document
        for index in document.line(at: characters.location)...document.line(at: NSMaxRange(characters)) {
            let line = document.lines[index]
            let style = EditorLineStyle(line)
            if line.isDone, !style.font.isCode {
                strike(line.content, style.font, color: style.color)
            } else {
                for span in line.spans where span.kind == .strikethrough {
                    let start = line.start + span.content.lowerBound
                    strike(start..<(start + span.content.count), style.font, color: style.color)
                }
            }
        }
    }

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
            NSRect(x: sides.minX, y: top, width: sides.width, height: thickness).fill()
        }
    }

    /// The whole of a line, which may have several rows. Its layout must be done.
    func rect(ofLine index: Int) -> NSRect {
        let line = page.document.lines[index]
        guard line.next > line.start, line.next <= textStorage?.length ?? 0 else { return extraLineFragmentRect }
        let first = lineFragmentRect(forGlyphAt: glyphIndexForCharacter(at: line.start), effectiveRange: nil)
        let last = lineFragmentRect(forGlyphAt: glyphIndexForCharacter(at: line.next - 1), effectiveRange: nil)
        return first.union(last)
    }
}
#endif
