/// Making lines that are written already another kind of block, as the bar above the iPhone's keyboard does. The menu
/// after a `/` works on an empty block instead (`turning`).
extension MarkdownDocument {
    /// What the menu of blocks calls the block at a place; nil for the title, a separator and other text that the menu
    /// has no name for.
    public func block(at place: Int) -> BlockMenu.Entry? {
        let line = lines[shownLine(at: place)]
        return BlockMenu.entries.first { isBlock(line, $0) }
    }

    /// Whether a line is what an entry makes of it.
    private func isBlock(_ line: MarkdownLine, _ entry: BlockMenu.Entry) -> Bool {
        switch line.kind {
        case .title, .rule: false
        case .code, .fence: entry.start == nil
        case .text: entry.start == (line.quoteDepth > 0 ? "> " : "")
        case .heading(level: 1): entry.start == "# "
        case .heading: entry.start == "## "
        case .bullet: entry.start == "- "
        case .numbered: entry.start == "1. "
        case .checkbox: entry.start == "- [ ] "
        }
    }

    /// The lines that a selection is in, code always with its backticks. Not the title, which is no block.
    private func blockLines(in selection: Range<Int>) -> ClosedRange<Int>? {
        var first = shownLine(at: selection.lowerBound)
        var last = max(first, shownLine(at: selection.upperBound))
        if lines[first].kind == .title { first += 1 }
        guard first <= last, first < lines.count else { return nil }
        if let block = codeBlock(at: first) { first = block.opening }
        if let block = codeBlock(at: last) { last = block.closing ?? block.content.last ?? block.opening }
        return first...last
    }

    /// Makes the lines of a selection what an entry says and keeps their text and its formats. When all of them are
    /// that already, they become text again.
    func converting(_ selection: Range<Int>, into entry: BlockMenu.Entry) -> TextEdit? {
        guard let range = blockLines(in: selection) else { return nil }
        // Empty lines between others stay empty.
        let written = range.filter { lines[$0].kind != .rule && !isEmptyText($0) }
        let changed = written.isEmpty ? range.filter { lines[$0].kind != .rule } : written
        guard !changed.isEmpty else { return nil }
        if changed.allSatisfy({ isBlock(lines[$0], entry) }) {
            guard entry.start != "" else { return nil }
            return converting(range, changed: Set(changed), into: BlockMenu.entries[0], keeping: selection)
        }
        return converting(range, changed: Set(changed), into: entry, keeping: selection)
    }

    private func isEmptyText(_ index: Int) -> Bool { lines[index].kind == .text && lines[index].content.isEmpty }

    /// A line of the new text.
    private struct NewLine {
        var start = ""
        var text = ""
        /// The line it is made from; nil for backticks.
        var source: Int?
    }

    private func converting(
        _ range: ClosedRange<Int>, changed: Set<Int>, into entry: BlockMenu.Entry, keeping selection: Range<Int>
    ) -> TextEdit? {
        var new: [NewLine] = []
        var number = NextNumber(after: range.lowerBound > 0 ? lines[range.lowerBound - 1].kind : nil)
        for index in range where !isBackticks(index) {
            let line = lines[index]
            let isKept = !changed.contains(index) || entry.start != nil && isBlock(line, entry)
            if isKept, entry.start != nil {
                // As it is, with its marks.
                let start = string(line.start..<line.contentStart)
                new.append(NewLine(start: start, text: string(line.content), source: index))
                if !isEmptyText(index) { number = NextNumber(after: line.kind) }
                continue
            }
            // An empty block of code has its text behind the backticks, where there is nothing.
            let text = line.kind == .fence(opens: true) ? "" : string(line.content)
            var start = entry.start ?? ""
            if entry.start == "1. " { start = number.next() }
            if line.level > 0, line.quoteDepth == 0, line.kind.isListItem, entry.isListItem {
                start = String(string(line.start..<line.contentStart).prefix { $0 == " " || $0 == "\t" }) + start
            }
            new.append(NewLine(start: start, text: text, source: index))
        }
        if entry.start == nil {
            let fence = backticks(around: new.map(\.text))
            new = [NewLine(text: fence)] + new + [NewLine(text: fence)]
        }
        return edit(of: range, to: new, keeping: selection)
    }

    /// Whether a line is the backticks around code; in an empty block those before it stand for its text.
    private func isBackticks(_ index: Int) -> Bool {
        guard case .fence = lines[index].kind else { return false }
        return !isReachable(index)
    }

    /// Longer than those in the code.
    private func backticks(around code: [String]) -> String {
        let longest = code.map { $0.drop { $0 == " " }.prefix { $0 == "`" }.count }.max() ?? 0
        return String(repeating: "`", count: max(3, longest + 1))
    }

    private func edit(of range: ClosedRange<Int>, to new: [NewLine], keeping selection: Range<Int>) -> TextEdit? {
        let whole = lines[range.lowerBound].start..<lines[range.upperBound].end
        let lineBreak = lineBreak(at: range.lowerBound)
        var text = ""
        var length = 0
        var starts: [Int: Int] = [:]
        for (index, line) in new.enumerated() {
            if let source = line.source { starts[source] = length + line.start.utf16.count }
            let isLast = index == new.count - 1
            let part = line.start + line.text + (isLast ? "" : line.source.map(self.lineBreak(at:)) ?? lineBreak)
            text += part
            length += part.utf16.count
        }
        /// The same letter of the same line.
        func moved(_ place: Int) -> Int {
            let index = shownLine(at: place)
            guard place >= whole.lowerBound, let start = starts[index] else {
                return min(place, whole.lowerBound)  // In the title.
            }
            let content = lines[index].kind == .fence(opens: true) ? 0 : lines[index].content.count
            return whole.lowerBound + start + min(max(0, place - lines[index].contentStart), content)
        }
        let start = moved(selection.lowerBound)
        return TextEdit(whole, text, selection: start..<max(start, moved(selection.upperBound)))
    }

    /// Counts on from the item above.
    private struct NextNumber {
        var number = 0
        var delimiter: Character = "."

        init(after kind: BlockKind?) {
            if case .numbered(let number, let delimiter)? = kind { (self.number, self.delimiter) = (number, delimiter) }
        }

        mutating func next() -> String {
            number += 1
            return "\(number)\(delimiter) "
        }
    }
}
