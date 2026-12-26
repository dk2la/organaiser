/// Deleting what is seen. The marks of a formatted text go with the last of it; what is left keeps its format.
extension MarkdownDocument {
    /// Deletes a selection.
    /// - Parameter staysOutside: whether the cursor was behind the marks of the text it deletes from, and stays there.
    func deleting(_ selection: Range<Int>, staysOutside: Bool = false) -> TextEdit? {
        // Everything was selected.
        if selection == 0..<units.count, !units.isEmpty { return TextEdit(selection, "", cursor: 0) }
        let (low, high) = (settled(selection.lowerBound), settled(selection.upperBound))
        guard low < high, showsAnything(in: low..<high) else { return nil }
        let (first, last) = (line(at: low), line(at: high))
        let isInOneBlock = codeBlock(at: first) == codeBlock(at: last)
        let isTitle = lines[first].kind == .title
        if first < last, !isTitle, low == lines[first].contentStart, high == lines[last].contentStart {
            return deletingLines(first..<last, isInOneBlock: isInOneBlock)
        }
        if first < last, isTitle || !isInOneBlock { return joining(low, high) }
        if lines[first].kind == .code { return TextEdit(low..<high, "", cursor: low) }
        return cutting(low, high, staysOutside: staysOutside)
    }

    /// Whole lines, so that the one after them stays what it is.
    private func deletingLines(_ range: Range<Int>, isInOneBlock: Bool) -> TextEdit {
        var start = lines[range.lowerBound].start
        let next = lines[range.upperBound]
        var kept = ""
        if !isInOneBlock {
            if let block = codeBlock(at: range.lowerBound) {
                if block.content.isEmpty || block.content.lowerBound == range.lowerBound {
                    start = lines[block.opening].start
                } else if let closing = block.closing {
                    kept += string(lines[closing].start..<lines[closing].next)
                }
            }
            if let block = codeBlock(at: range.upperBound) {
                kept += string(lines[block.opening].start..<lines[block.opening].next)
            }
        }
        let cursor = start + kept.utf16.count + next.prefix
        return TextEdit(start..<next.start, kept, cursor: cursor)
    }

    /// Joins two lines of which one is code or the title: the rest of the second goes on in the first as it is seen,
    /// and what remains of a code block stays one.
    private func joining(_ low: Int, _ high: Int) -> TextEdit {
        let (first, last) = (line(at: low), line(at: high))
        var rest = shownText(in: high..<max(high, lines[last].end))
        var end = lines[last].end
        if let closing = codeBlock(at: first)?.closing {
            rest += lineBreak(at: first) + string(lines[closing].range)
        }
        if let block = codeBlock(at: last) {
            if last + 1 < block.content.upperBound {
                // The lines of code that are left need their backticks again.
                rest += lineBreak(at: last) + string(lines[block.opening].range) + lineBreak(at: last)
                end = lines[last].next
            } else if let closing = block.closing {
                end = lines[closing].end
            }
        }
        switch lines[first].kind {
        case .title, .code: return TextEdit(low..<end, rest, cursor: low)
        case .fence:
            let lineBreak = lineBreak(at: first)
            return TextEdit(low..<end, lineBreak + rest, cursor: low + lineBreak.utf16.count)
        default:
            var edit = cutting(low, lines[first].end)
            edit.range = edit.range.lowerBound..<end
            edit.text += rest
            return edit
        }
    }

    // MARK: Within text

    /// What a cut does to the formatted texts around it.
    private struct CutSpans {
        /// Something is left before the cut only, or after it only.
        var ending: [AbsoluteSpan] = []
        var starting: [AbsoluteSpan] = []
        /// Something is left on both sides, and a line break comes between them.
        var halved: [AbsoluteSpan] = []
        /// Nothing is left.
        var gone: [AbsoluteSpan] = []

        /// All that need marks at their end, the inner one first, and at their start, the outer one first.
        var closing: [AbsoluteSpan] { (ending + halved).sorted { $0.range.upperBound < $1.range.upperBound } }
        var opening: [AbsoluteSpan] { (starting + halved).sorted { $0.range.lowerBound < $1.range.lowerBound } }
    }

    struct AbsoluteSpan: Hashable {
        let kind: InlineSpan.Kind
        let range: Range<Int>
        let content: Range<Int>

        init(_ span: InlineSpan, in line: MarkdownLine) {
            (kind, range, content) = (span.kind, span.range.moved(by: line.start), span.content.moved(by: line.start))
        }

        var opening: Range<Int> { range.lowerBound..<content.lowerBound }
        var closing: Range<Int> { content.upperBound..<range.upperBound }
    }

    func spans(in index: Int) -> [AbsoluteSpan] { lines[index].spans.map { AbsoluteSpan($0, in: lines[index]) } }

    private func cut(_ low: Int, _ high: Int, separates: Bool) -> CutSpans {
        let (first, last) = (line(at: low), line(at: high))
        var result = CutSpans()
        for span in Set(spans(in: first) + spans(in: last)) {
            let content = span.content
            let isBefore = content.lowerBound < low
                && showsAnything(in: content.lowerBound..<min(low, content.upperBound))
            let isAfter = high < content.upperBound
                && showsAnything(in: max(high, content.lowerBound)..<content.upperBound)
            let touches = span.range.lowerBound <= high && span.range.upperBound >= low
            guard touches else { continue }
            switch (isBefore, isAfter) {
            case (true, true): if separates { result.halved.append(span) }
            case (true, false): if span.range.upperBound > low { result.ending.append(span) }
            case (false, true): if span.range.lowerBound < high { result.starting.append(span) }
            case (false, false): if low < high { result.gone.append(span) }
            }
        }
        return result
    }

    /// Takes out what is between the places and puts `middle` there, which may break the line. White space next to
    /// the marks goes outside of them, where it does not end the format.
    /// - Parameter goesOn: whether typing after `middle` goes on in the format that it stands in.
    func cutting(
        _ low: Int, _ high: Int, putting middle: String = "", staysOutside: Bool = false, goesOn: Bool = false
    ) -> TextEdit {
        let isSeparate = !middle.isEmpty
        let cut = cut(low, high, separates: isSeparate)
        let (left, right) = (blanks(before: low, in: cut.closing), blanks(after: high, in: cut.opening))
        let (blankBefore, blankAfter) = (string(left..<low), string(high..<right))
        let start = ((cut.gone + cut.starting).map(\.range.lowerBound) + [left]).min() ?? left
        let end = ((cut.gone + cut.ending).map(\.range.upperBound) + [right]).max() ?? right
        var closing = cut.closing.map { string($0.closing) }.joined()
        var opening = cut.opening.map { string($0.opening) }.joined()
        if !isSeparate, left == low, right == high, !cut.ending.isEmpty,
           cut.closing.reversed().map(\.kind) == cut.opening.map(\.kind) {
            (closing, opening) = ("", "")  // They become one.
        }
        let before = closing + blankBefore
        var cursor = start
        if isSeparate || staysOutside || !blankBefore.isEmpty {
            cursor += before.utf16.count + middle.utf16.count
            if goesOn, !cut.halved.isEmpty, blankAfter.isEmpty { cursor += opening.utf16.count }
        } else if cut.ending.isEmpty, blankAfter.isEmpty, start == lines[line(at: low)].contentStart,
                  cut.opening.allSatisfy(\.kind.isEmphasis) {
            cursor += opening.utf16.count  // As a cursor put at the start of a line.
        }
        var edit = TextEdit(start..<end, before + middle + blankAfter + opening, cursor: cursor)
        if !isSeparate, !blankBefore.isEmpty, !closing.isEmpty {
            edit.openMarks = start..<(start + closing.utf16.count)
        }
        return edit
    }

    /// Where the white space begins that must not stand before the marks at the end of these.
    private func blanks(before place: Int, in spans: [AbsoluteSpan]) -> Int {
        guard spans.contains(where: \.kind.isEmphasis), let start = spans.map(\.content.lowerBound).max() else {
            return place
        }
        var left = place
        while left > start, units[left - 1].isBlank { left -= 1 }
        return left == start ? place : left
    }

    private func blanks(after place: Int, in spans: [AbsoluteSpan]) -> Int {
        guard spans.contains(where: \.kind.isEmphasis), let end = spans.map(\.content.upperBound).min() else {
            return place
        }
        var right = place
        while right < end, units[right].isBlank { right += 1 }
        return right == end ? place : right
    }

    // MARK: Backspace

    func deletingBackward(from cursor: Int) -> TextEdit? {
        let place = settled(cursor)
        let index = line(at: place)
        let line = lines[index]
        if !showsAnything(in: line.contentStart..<max(line.contentStart, place)) { return deletingAtStart(of: index) }
        guard let last = shown(in: line.contentStart..<place).last else { return nil }
        let character = (last.upperBound - lastCharacter(in: last))..<last.upperBound
        return deleting(character, staysOutside: last.upperBound < place)
    }

    /// Turns a block back into text; text goes on in the line above.
    private func deletingAtStart(of index: Int) -> TextEdit? {
        let line = lines[index]
        switch line.kind {
        case .title: return nil
        case .code, .fence:
            guard let block = codeBlock(at: index) else { return nil }
            if index > block.content.lowerBound {
                return TextEdit(lines[index - 1].end..<line.contentStart, "", cursor: lines[index - 1].end)
            }
            return withoutFences(block)
        case .text where line.quoteDepth == 0: return joiningWithLineAbove(index)
        case .rule: return TextEdit(line.range, "", cursor: line.start)
        default:
            // Out of a list first, then out of the quote.
            let quote = line.kind == .text ? 0 : quotePrefix(of: index).count
            return TextEdit((line.start + quote)..<line.contentStart, "", cursor: line.start + quote)
        }
    }

    private func joiningWithLineAbove(_ index: Int) -> TextEdit? {
        guard index > 0 else { return nil }
        let (line, above) = (lines[index], lines[index - 1])
        switch above.kind {
        case .rule: return TextEdit(above.start..<line.start, "", cursor: above.start)
        case .fence:
            // Into the code above.
            guard let block = codeBlock(at: index - 1), line.length > 0 else {
                return TextEdit(above.end..<line.end, "", cursor: settled(above.end))
            }
            let place = lines[block.content.last ?? block.opening].end
            let isEmpty = block.content.isEmpty
            let text = (isEmpty ? lineBreak(at: block.opening) : "") + shownText(in: line.content)
            let rest = string(place..<above.end)
            return TextEdit(
                place..<line.end, text + rest, cursor: place + (isEmpty ? lineBreak(at: block.opening).utf16.count : 0))
        case .title:
            return TextEdit(above.end..<line.end, shownText(in: line.content), cursor: above.end)
        default:
            return TextEdit(above.end..<line.contentStart, "", cursor: above.end)
        }
    }

    /// The code as lines of text.
    private func withoutFences(_ block: CodeBlock) -> TextEdit {
        let start = lines[block.opening].start
        let end = lines[block.closing ?? (block.content.last ?? block.opening)].end
        let text = block.content.map { index in
            let isLast = index == block.content.upperBound - 1
            return string(lines[index].contentStart..<(isLast ? lines[index].end : lines[index].next))
        }.joined()
        return TextEdit(start..<end, text, cursor: start)
    }

    func deletingForward(from cursor: Int) -> TextEdit? {
        let place = settled(cursor)
        guard let next = nextShown(from: place) else { return nil }
        let end = next.lowerBound + firstCharacter(in: next)
        guard units[next.lowerBound].isLineBreak else { return deleting(next.lowerBound..<end) }
        let (first, last) = (line(at: place), shownLine(at: end))
        let start = lines[last].contentStart
        if lines[first].kind == .text, lines[first].length == 0 {
            // The next line moves up as it is.
            let line = lines[first]
            return TextEdit(line.start..<line.next, "", cursor: start - line.breakLength)
        }
        guard lines[first].kind != .title, codeBlock(at: first) == codeBlock(at: last) else {
            return joining(place, start)
        }
        return TextEdit(next.lowerBound..<start, "", cursor: place)
    }

    // MARK: Lines

    /// The line break that a new line gets: the one the lines around it have.
    func lineBreak(at index: Int) -> String {
        if lines[index].breakLength > 0 { return string(lines[index].end..<lines[index].next) }
        return index > 0 ? string(lines[index - 1].end..<lines[index - 1].next) : "\n"
    }

    /// The marks of the quote at the start of a line.
    func quotePrefix(of index: Int) -> Range<Int> {
        let line = lines[index]
        guard line.quoteDepth > 0 else { return 0..<0 }
        var (end, depth) = (line.start, 0)
        while end < line.contentStart, depth < line.quoteDepth {
            if units[end] == UInt16(ascii: ">") { depth += 1 }
            end += 1
        }
        if end < line.contentStart, units[end].isBlank { end += 1 }
        return 0..<(end - line.start)
    }
}
