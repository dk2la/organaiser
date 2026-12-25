/// A text in Markdown as the editor sees it: its lines, what each of them is, and which characters are marks that are
/// not shown. The text itself is never changed by reading it: what is stored is what is being edited, so whatever the
/// user leaves alone stays as it was to the byte, also Markdown that the editor does not know.
///
/// `replace(_:with:)` reads only the lines again that a change can matter to, which keeps typing in a long text fast.
public struct MarkdownDocument: Hashable, Sendable {
    /// The text in UTF-16 units, as the text views of the system count.
    public private(set) var units: [UInt16]
    /// At least one, which may be empty.
    public private(set) var lines: [MarkdownLine]
    /// Whether the first line is the title of a Note.
    public let hasTitle: Bool

    public init(_ text: String = "", hasTitle: Bool) {
        units = Array(text.utf16)
        lines = []
        self.hasTitle = hasTitle
        lines = scan(from: 0, isFirst: true, after: ScanState()) { _ in false }
    }

    public var text: String { String(decoding: units, as: UTF16.self) }

    /// Replaces a part of the text. Returns the lines that are to be shown again.
    @discardableResult
    public mutating func replace(_ range: Range<Int>, with new: some Collection<UInt16>) -> Range<Int> {
        var first = line(at: range.lowerBound)
        // A line feed after a carriage return would become one break with it.
        if first > 0, range.lowerBound == lines[first].start, units[range.lowerBound - 1] == 0x0D { first -= 1 }
        let last = line(at: range.upperBound)
        let change = new.count - range.count
        let end = lines[last].next + change
        let isLast = last == lines.count - 1
        units.replaceSubrange(range, with: new)
        let state = first > 0 ? lines[first - 1].state : ScanState()
        var fresh = scan(from: lines[first].start, isFirst: first == 0, after: state) { !isLast && $0.next >= end }
        // The lines below move; those that now follow on something else may have become something else.
        var next = last + 1
        while next < lines.count, let before = fresh.last?.state, before != lines[next - 1].state {
            var scanner = LineScanner(units, at: lines[next].start + change, after: before)
            fresh.append(scanner.scan())
            next += 1
        }
        if change != 0 { for index in next..<lines.count { lines[index].start += change } }
        lines.replaceSubrange(first..<next, with: fresh)
        return first..<(first + fresh.count)
    }

    /// Reads lines until `isEnd` says that the last one was enough, or the text is over.
    private func scan(
        from start: Int, isFirst: Bool, after state: ScanState, until isEnd: (MarkdownLine) -> Bool
    ) -> [MarkdownLine] {
        var (start, state, isTitle) = (start, state, isFirst && hasTitle)
        var lines: [MarkdownLine] = []
        while true {
            var scanner = LineScanner(units, at: start, after: state)
            let line = isTitle ? scanner.title() : scanner.scan()
            lines.append(line)
            guard line.breakLength > 0, !isEnd(line) else { return lines }
            (start, state, isTitle) = (line.next, line.state, false)
        }
    }

    /// The line that a place is in.
    public func line(at place: Int) -> Int {
        var (low, high) = (0, lines.count - 1)
        while low < high {
            let middle = (low + high + 1) / 2
            if lines[middle].start <= place { low = middle } else { high = middle - 1 }
        }
        return low
    }

    func string(_ range: Range<Int>) -> String { String(decoding: units[range], as: UTF16.self) }
}
