import Foundation

/// Pasting text and Markdown, and copying as Markdown.
extension MarkdownDocument {
    func pasting(_ text: String, over selection: Range<Int>) -> TextEdit? {
        let pasted = text.split(omittingEmptySubsequences: false, whereSeparator: Self.isBreak).map(String.init)
        guard !text.isEmpty else { return deleting(selection) }
        if pasted.count == 1, !selection.isEmpty, line(at: selection.lowerBound) == line(at: selection.upperBound),
           text.wholeMatch(of: /https?:\/\/\S+/) != nil, let edit = linking(selection, to: text) { return edit }
        return replacing(selection) { document, cursor in
            guard let edit = document.inserting(pasted, at: cursor) else { return nil }
            guard let fence = document.fence(openedBy: edit, at: cursor) else { return edit }
            // It ends in a block of code that is not closed: the rest of the Note would become code.
            let marks = String(repeating: fence.mark == UInt16(ascii: "~") ? "~" : "`", count: fence.count)
            let isAtEnd = cursor == document.lines[document.line(at: cursor)].end
            return document.inserting(pasted + [marks] + (isAtEnd ? [] : [""]), at: cursor)
        }
    }

    private func fence(openedBy edit: TextEdit, at cursor: Int) -> ScanState.Fence? {
        guard lines[line(at: cursor)].state.fence == nil else { return nil }
        var copy = self
        copy.apply(edit)
        return copy.lines[copy.line(at: edit.selection.upperBound)].state.fence
    }

    private static func isBreak(_ character: Character) -> Bool {
        character.utf16.count <= 2 && character.utf16.allSatisfy(\.isLineBreak)
    }

    private func inserting(_ pasted: [String], at cursor: Int) -> TextEdit? {
        let index = line(at: cursor)
        let line = lines[index]
        let lineBreak = lineBreak(at: index)
        var text = pasted.joined(separator: lineBreak)
        let kinds = MarkdownDocument(text, hasTitle: false).lines
        switch line.kind {
        case .code:
            let indent = string(line.start..<line.contentStart)
            return replacingCode(cursor..<cursor, with: pasted.joined(separator: lineBreak + indent))
        case .title:
            if kinds[0].kind != .text { text.removeFirst(kinds[0].prefix) }
            return TextEdit(cursor..<cursor, text, cursor: cursor + text.utf16.count)
        case .fence, .rule: return typing(text, at: cursor)
        default: break
        }
        let isEmpty = line.content.isEmpty
        if isEmpty, kinds[0].kind != .text || kinds[0].quoteDepth > 0 {
            return TextEdit(line.range, text, cursor: line.start + text.utf16.count)
        }
        if line.kind.isListItem, pasted.count > 1, kinds.allSatisfy({ $0.kind == .text && $0.length > 0 }) {
            text = asItems(pasted, after: index)
        }
        guard pasted.count > 1 else { return typing(text, at: cursor) }
        return cutting(cursor, cursor, putting: text)
    }

    /// Every line as an item of the list.
    private func asItems(_ pasted: [String], after index: Int) -> String {
        var copy = self
        var text = pasted[0]
        for line in pasted.dropFirst() {
            let end = copy.lines[index].end
            let start = copy.nextItem(after: index)
            text += lineBreak(at: index) + start + line
            copy.replace(copy.lines[index].start..<end, with: Array((start + line).utf16))
        }
        return text
    }

    // MARK: Copying

    /// The Markdown of a selection: with the marks of a list, a quote or code when it goes over several lines, and
    /// with those around a bold text that is only partly selected.
    public func markdown(in selection: Range<Int>) -> String {
        guard !selection.isEmpty else { return "" }
        let (low, high) = (settled(selection.lowerBound), settled(selection.upperBound))
        let (first, last) = (line(at: low), line(at: max(low, high)))
        guard low < high || selection.lowerBound < low else { return "" }
        guard first < last else { return markdown(in: low..<max(low, high), ofLine: first, selection: selection) }
        let (block, lastBlock) = (codeBlock(at: first), codeBlock(at: last))
        let isCode = block != nil && block == lastBlock
        var result = ""
        for index in first...last {
            let line = lines[index]
            let shown = (index == first ? low : line.contentStart)..<(index == last ? high : line.end)
            // The marks of the block, where it is selected from its start. Code from one block is code only.
            if !isCode, index > first || low == line.contentStart {
                result += string(line.start..<line.contentStart)
            }
            result += part(of: index, shown)
            if index < last { result += string(line.end..<line.next) }
        }
        guard !isCode else { return result }
        if let block, lines[first].kind == .code {
            result = string(lines[block.opening].start..<lines[block.opening].next) + result
        }
        if let lastBlock, let closing = lastBlock.closing, lines[last].kind == .code {
            result += lineBreak(at: last) + string(lines[closing].range)
        }
        return result
    }

    private func markdown(in range: Range<Int>, ofLine index: Int, selection: Range<Int>) -> String {
        let line = lines[index]
        let isWhole = selection.lowerBound <= line.start && line.prefix > 0
        let start = isWhole ? string(line.start..<line.contentStart) : ""
        let end = selection.upperBound >= line.next ? string(line.end..<line.next) : ""
        return start + part(of: index, range) + end
    }

    /// A part of a line with the marks that are outside of it.
    private func part(of index: Int, _ range: Range<Int>) -> String {
        guard !range.isEmpty else { return "" }
        let cut = spans(in: index).filter { showsAnything(in: $0.content.clamped(to: range)) }
        let opening = cut.filter { $0.range.lowerBound < range.lowerBound }
        let closing = cut.filter { $0.range.upperBound > range.upperBound }
            .sorted { $0.range.upperBound < $1.range.upperBound }
        var (low, high) = (range.lowerBound, range.upperBound)
        // Marks that are cut off are written again; white space stays outside of them.
        if !opening.isEmpty { while low < high, units[low].isBlank { low += 1 } }
        if !closing.isEmpty { while high > low, units[high - 1].isBlank { high -= 1 } }
        return string(range.lowerBound..<low) + opening.map { string($0.opening) }.joined() + string(low..<high)
            + closing.map { string($0.closing) }.joined() + string(high..<range.upperBound)
    }
}
