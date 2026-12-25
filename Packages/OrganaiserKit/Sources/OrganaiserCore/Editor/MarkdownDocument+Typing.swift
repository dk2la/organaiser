/// What typing and Return do beyond putting characters into the text.
extension MarkdownDocument {
    func typing(_ text: String, at cursor: Int) -> TextEdit {
        let index = line(at: cursor)
        let line = lines[index]
        let plain = TextEdit(cursor..<cursor, text, cursor: cursor + text.utf16.count)
        switch line.kind {
        case .title: return plain
        case .code: return typingCode(text, at: cursor) ?? plain
        case .fence:
            // Into the empty block, not behind its backticks.
            let start = lineBreak(at: index) + codeIndent(at: index) + text
            return TextEdit(line.end..<line.end, start, cursor: line.end + start.utf16.count)
        case .rule:
            // `***` may still become `***bold***`.
            guard units[line.start..<line.end].contains(UInt16(ascii: "-")) else { return plain }
            let start = lineBreak(at: index) + text
            return TextEdit(line.end..<line.end, start, cursor: line.end + start.utf16.count)
        default: return completing(text, at: cursor, in: index) ?? typingSpace(text, at: cursor, in: index) ?? plain
        }
    }

    /// `[] ` and three backticks at the start of a line; the other marks are Markdown as they are typed.
    private func completing(_ text: String, at cursor: Int, in index: Int) -> TextEdit? {
        let line = lines[index]
        let start = line.contentStart..<max(cursor, line.contentStart)
        let typed = string(start) + text
        switch typed {
        case "[]", "[ ]", "[x] ", "[X] ":
            guard line.kind == .text || line.kind == .bullet else { return nil }
            let box = (line.kind == .bullet ? "" : "- ") + (typed.contains("]") && typed.count < 4 ? "[ ] " : "[x] ")
            return TextEdit(start, box, cursor: start.lowerBound + box.utf16.count)
        case " " where line.kind.isCheckbox && cursor == line.contentStart:
            return TextEdit(cursor: cursor)  // The space after `[]`, which has become a checkbox already.
        case "```" where line.kind == .text:
            return codeBlock(around: string(cursor..<line.end), in: index)
        default: return nil
        }
    }

    /// Replaces the text of a line by a block of code.
    func codeBlock(around code: String, in index: Int) -> TextEdit {
        let line = lines[index]
        let lineBreak = lineBreak(at: index)
        let next = lineBreak + string(line.start..<line.contentStart)
        let start = "```" + next
        return TextEdit(
            line.content, start + code + next + "```", cursor: line.contentStart + start.utf16.count)
    }

    /// White space at the end of a bold text goes behind its marks: before them it would end the format.
    private func typingSpace(_ text: String, at cursor: Int, in index: Int) -> TextEdit? {
        guard !text.isEmpty, text.utf16.allSatisfy(\.isBlank) else { return nil }
        let ending = spans(in: index).filter {
            $0.kind.isEmphasis && $0.content.lowerBound < cursor && $0.range.upperBound > cursor
                && !showsAnything(in: cursor..<max(cursor, $0.content.upperBound))
        }
        guard let end = ending.map(\.range.upperBound).max() else { return nil }
        var edit = TextEdit(cursor..<end, string(cursor..<end) + text, cursor: end + text.utf16.count)
        edit.openMarks = cursor..<end
        return edit
    }

    /// Goes on in the format that a space has left (see `TextEdit.openMarks`).
    func reopening(_ marks: Range<Int>, with text: String, at cursor: Int) -> TextEdit? {
        guard marks.upperBound < cursor, cursor <= units.count, let first = text.first, !first.isWhitespace,
              units[marks.upperBound..<cursor].allSatisfy(\.isBlank) else { return nil }
        let start = string(marks.upperBound..<cursor) + text
        return TextEdit(
            marks.lowerBound..<cursor, start + string(marks), cursor: marks.lowerBound + start.utf16.count)
    }

    // MARK: Code

    /// The white space that a line of the block of code at `index` starts with, which is not shown.
    private func codeIndent(at index: Int) -> String {
        guard let block = codeBlock(at: index) else { return "" }
        if let first = block.content.first { return string(lines[first].start..<lines[first].contentStart) }
        return string(lines[block.opening].range.prefix { units[$0].isBlank || units[$0] == UInt16(ascii: ">") })
    }

    /// Backticks typed into code: on a line of their own they end the block at its end, and are code elsewhere.
    private func typingCode(_ text: String, at cursor: Int) -> TextEdit? {
        let index = line(at: cursor)
        let line = lines[index]
        guard let fence = line.state.fence, let block = codeBlock(at: index) else { return nil }
        let new = string(line.contentStart..<cursor) + text + string(cursor..<line.end)
        guard LineScanner.closes(Array(new.utf16)[...], fence) else { return nil }
        if index + 1 == block.content.upperBound { return leavingCode(block, without: index) }
        return replacingCode(cursor..<cursor, with: text)
    }

    /// Replaces code, with longer backticks around it when it has a line of them itself.
    func replacingCode(_ range: Range<Int>, with text: String) -> TextEdit {
        let index = line(at: range.lowerBound)
        let plain = TextEdit(range, text, cursor: range.lowerBound + text.utf16.count)
        guard let block = codeBlock(at: index), let first = block.content.first, let last = block.content.last,
              let fence = lines[first].state.fence else { return plain }
        let content = lines[first].start..<lines[last].end
        let new = string(content.lowerBound..<range.lowerBound) + text + string(range.upperBound..<content.upperBound)
        let longest = new.split(whereSeparator: \.isNewline).map { line in
            let shown = line.utf16.drop { $0.isBlank || $0 == UInt16(ascii: ">") }
            return LineScanner.closes(Array(shown)[...], fence) ? shown.prefix { $0 == fence.mark }.count : 0
        }.max() ?? 0
        guard longest > 0 else { return plain }
        let more = String(repeating: fence.mark == UInt16(ascii: "~") ? "~" : "`", count: longest + 1 - fence.count)
        let opening = lines[block.opening]
        let marks = opening.start + opening.range.prefix { units[$0] != fence.mark }.count
        var result = more + string(marks..<content.lowerBound) + new
        var end = content.upperBound
        if let closing = block.closing {
            result += string(end..<lines[closing].end) + more
            end = lines[closing].end
        }
        return TextEdit(marks..<end, result, cursor: plain.selection.lowerBound + more.utf16.count)
    }

    /// Goes on with text below a block of code, whose last line is dropped.
    private func leavingCode(_ block: CodeBlock, without last: Int) -> TextEdit {
        let opening = lines[block.opening]
        let end = lines[block.closing ?? block.content.last ?? block.opening].end
        // Only what a quote needs stays before the text.
        guard last > block.content.lowerBound else {
            return TextEdit(opening.start..<end, "", cursor: opening.start)
        }
        let start = lines[last - 1].end
        let marks = opening.range.drop { units[$0].isBlank || units[$0] == UInt16(ascii: ">") }
        let closing = block.closing.map { string(lines[$0].range) }
            ?? codeIndent(at: block.opening) + string(marks.prefix { units[$0] == units[marks.lowerBound] })
        let text = lineBreak(at: last - 1) + closing + lineBreak(at: last - 1)
        return TextEdit(start..<end, text, cursor: start + text.utf16.count)
    }

    // MARK: Return

    func splitting(at cursor: Int) -> TextEdit? {
        let index = line(at: cursor)
        let line = lines[index]
        let isEmpty = string(line.content).allSatisfy(\.isWhitespace)
        switch line.kind {
        case .code, .fence:
            guard let block = codeBlock(at: index) else { return nil }
            if block.content.isEmpty { return leavingCode(block, without: block.content.lowerBound) }
            if isEmpty, index + 1 == block.content.upperBound { return leavingCode(block, without: index) }
            return breakingLine(at: cursor)
        case _ where isEmpty && line.kind.isListItem && line.level > 0:
            return outdenting(cursor..<cursor)
        case _ where isEmpty && (line.kind.isListItem || line.quoteDepth > 0):
            return TextEdit(line.range, "", cursor: line.start)
        case .heading where !showsAnything(in: line.contentStart..<max(line.contentStart, cursor)) && !isEmpty:
            // The heading moves down.
            let new = lineBreak(at: index)
            return TextEdit(line.start..<line.start, new, cursor: cursor + new.utf16.count)
        case .title:
            let new = lineBreak(at: index)
            return TextEdit(cursor..<cursor, new, cursor: cursor + new.utf16.count)
        default: return breaking(at: cursor, with: lineBreak(at: index) + nextItem(after: index))
        }
    }

    /// Shift-Return.
    func breakingLine(at cursor: Int) -> TextEdit? {
        let index = line(at: cursor)
        let line = lines[index]
        let new = lineBreak(at: index)
        switch line.kind {
        case .title, .rule: return TextEdit(cursor..<cursor, new, cursor: cursor + new.utf16.count)
        case .code, .fence:
            let start = new + codeIndent(at: index)
            let place = max(cursor, line.contentStart)
            return TextEdit(place..<place, start, cursor: place + start.utf16.count)
        case .bullet, .numbered, .checkbox:
            // As far in as the text of the item.
            let mark = itemMark(in: index)
            let indent = string(line.start..<mark.lowerBound) + String(repeating: " ", count: mark.count)
            return breaking(at: cursor, with: new + indent)
        default:
            let start = string(line.start..<line.contentStart).prefix { $0 != "#" }
            return breaking(at: cursor, with: new + start)
        }
    }

    private func breaking(at cursor: Int, with middle: String) -> TextEdit {
        let place = separation(at: cursor)
        return cutting(place, place, putting: middle, goesOn: true)
    }

    /// The place among the marks at the cursor where a line break leaves the formatted texts before and after it whole.
    private func separation(at cursor: Int) -> Int {
        let line = lines[line(at: cursor)]
        var place = cursor
        for mark in line.marks where !mark.opens && line.start + mark.range.lowerBound == place {
            place = line.start + mark.range.upperBound
        }
        for mark in line.marks.reversed() where mark.opens && line.start + mark.range.upperBound == place {
            place = line.start + mark.range.lowerBound
        }
        return place
    }
}

extension BlockKind {
    var isCheckbox: Bool { if case .checkbox = self { true } else { false } }
}
