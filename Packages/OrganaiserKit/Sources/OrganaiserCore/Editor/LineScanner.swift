/// Finds out what one line is.
struct LineScanner {
    private let units: [UInt16]
    private let start: Int
    private let end: Int
    private let breakLength: Int
    private var state: ScanState
    /// How far the marks at the start are read.
    private var place: Int

    /// - Parameter start: where the line starts in `units`.
    init(_ units: [UInt16], at start: Int, after state: ScanState) {
        self.units = units
        self.start = start
        self.state = state
        place = start
        var end = start
        while end < units.count, !units[end].isLineBreak { end += 1 }
        self.end = end
        let isPair = end + 1 < units.count && units[end] == 0x0D && units[end + 1] == 0x0A
        breakLength = isPair ? 2 : min(1, units.count - end)
    }

    /// The first line of a Note.
    mutating func title() -> MarkdownLine { line(.title, upTo: start, spans: []) }

    mutating func scan() -> MarkdownLine {
        if let fence = state.fence {
            if let line = scanCode(in: fence) { return line }
            state.fence = nil
            place = start
        }
        let depth = readQuotes()
        if depth != state.quoteDepth { state.items = [] }
        state.quoteDepth = depth
        let (columns, content) = indentation()
        guard content < end else {
            (state.before, state.lastNumber) = (.blank, nil)
            return line(.text, upTo: place, spans: [])
        }
        return fence(columns, content) ?? rule(columns, content) ?? heading(columns, content)
            ?? listItem(columns, content) ?? text(columns, content)
    }

    // MARK: Kinds of lines

    private mutating func scanCode(in fence: ScanState.Fence) -> MarkdownLine? {
        if fence.quoteDepth > 0, readQuotes(atMost: fence.quoteDepth) < fence.quoteDepth { return nil }
        let (columns, content) = indentation()
        if columns - fence.indent <= 3, Self.closes(units[content..<end], fence) {
            state.fence = nil
            state.before = .other
            return line(.fence(opens: false), upTo: end, level: fence.level, isDone: fence.isDone, spans: [])
        }
        var column = 0
        while place < content, column < fence.indent {
            column = Self.column(after: units[place], at: column)
            place += 1
        }
        return line(.code, upTo: place, level: fence.level, isDone: fence.isDone, spans: [])
    }

    /// Whether a line of code with this text would end the block.
    static func closes(_ text: ArraySlice<UInt16>, _ fence: ScanState.Fence) -> Bool {
        let marks = text.prefix { $0 == fence.mark }.count
        return marks >= fence.count && text.dropFirst(marks).allSatisfy(\.isBlank)
    }

    private mutating func fence(_ columns: Int, _ content: Int) -> MarkdownLine? {
        let mark = units[content]
        guard mark == UInt16(ascii: "`") || mark == UInt16(ascii: "~"),
              columns < 4 || !state.items.isEmpty else { return nil }
        let count = units[content..<end].prefix { $0 == mark }.count
        guard count >= 3,
              mark == UInt16(ascii: "~") || !units[(content + count)..<end].contains(mark) else { return nil }
        let level = enter(columns)
        let isDone = state.items.last?.isDone ?? false
        state.fence = ScanState.Fence(
            mark: mark, count: count, indent: columns, quoteDepth: state.quoteDepth, level: level, isDone: isDone)
        state.before = .other
        return line(.fence(opens: true), upTo: end, level: level, isDone: isDone, spans: [])
    }

    private mutating func rule(_ columns: Int, _ content: Int) -> MarkdownLine? {
        let mark = units[content]
        guard "-*_".utf16.contains(mark), columns < 4 else { return nil }
        let count = units[content..<end].prefix { $0 == mark }.count
        guard count >= 3, units[(content + count)..<end].allSatisfy(\.isBlank) else { return nil }
        state.items = []
        state.before = .other
        return line(.rule, upTo: end, spans: [])
    }

    private mutating func heading(_ columns: Int, _ content: Int) -> MarkdownLine? {
        let level = units[content..<end].prefix { $0 == UInt16(ascii: "#") }.count
        let after = content + level
        guard (1...6).contains(level), after < end, units[after].isBlank, columns < 4 || !state.items.isEmpty else {
            return nil
        }
        let inList = enter(columns)
        state.before = .other
        return line(.heading(level: level), upTo: skipBlanks(from: after), level: inList)
    }

    private mutating func listItem(_ columns: Int, _ content: Int) -> MarkdownLine? {
        guard let marker = readMarker(at: content) else { return nil }
        let sibling = leaveItems(at: columns)
        var item = ScanState.Item(indent: columns, isDone: false)
        var kind = BlockKind.bullet
        if let number = marker.number, let delimiter = marker.delimiter {
            var shown = number
            // An empty line ends the counting: what comes after it may be a list of its own.
            if state.before != .blank, let before = sibling?.number, sibling?.delimiter == delimiter {
                shown = before + 1
            }
            (item.number, item.delimiter, state.lastNumber) = (shown, delimiter, shown)
            kind = .numbered(shown, delimiter: delimiter)
        }
        var text = skipBlanks(from: marker.end)
        if let isDone = box(at: text) {
            kind = .checkbox(isDone: isDone)
            item.isDone = isDone
            text = skipBlanks(from: text + 3)
        }
        let level = state.items.count
        state.items.append(item)
        state.before = .other
        return line(kind, upTo: text, level: level, isDone: item.isDone)
    }

    private mutating func text(_ columns: Int, _ content: Int) -> MarkdownLine {
        let level = enter(columns)
        state.before = .text
        return line(.text, upTo: level > 0 ? content : place, level: level, isDone: state.items.last?.isDone ?? false)
    }

    private func line(
        _ kind: BlockKind, upTo contentStart: Int, level: Int = 0, isDone: Bool = false,
        spans known: [InlineSpan]? = nil
    ) -> MarkdownLine {
        let spans = known ?? InlineScanner.spans(in: units, contentStart..<end, from: start)
        return MarkdownLine(
            start: start, length: end - start, breakLength: breakLength, kind: kind, quoteDepth: state.quoteDepth,
            level: level, isDone: isDone, prefix: contentStart - start, spans: spans, marks: InlineMark.all(of: spans),
            state: state)
    }

    // MARK: Lists

    private struct Marker {
        var number: Int?
        var delimiter: Character?
        var end: Int
    }

    /// `- `, `* `, `+ `, `1. ` or `1) `.
    private func readMarker(at content: Int) -> Marker? {
        if [UInt16(ascii: "-"), UInt16(ascii: "*"), UInt16(ascii: "+")].contains(units[content]) {
            guard content + 1 < end, units[content + 1].isBlank else { return nil }
            return Marker(end: content + 1)
        }
        let digits = units[content..<end].prefix { $0.isDigit }
        let after = content + digits.count
        guard (1...9).contains(digits.count), after + 1 < end, units[after + 1].isBlank else { return nil }
        guard units[after] == UInt16(ascii: ".") || units[after] == UInt16(ascii: ")") else { return nil }
        let number = digits.reduce(0) { $0 * 10 + Int($1 - 0x30) }
        // A line of text may well begin with a date, such as "25. December".
        if state.before == .text, state.items.isEmpty, number != 1, number != (state.lastNumber ?? 0) + 1 { return nil }
        return Marker(number: number, delimiter: units[after] == UInt16(ascii: ".") ? "." : ")", end: after + 1)
    }

    /// Whether `[ ]` or `[x]` stands there, and whether it is ticked.
    private func box(at place: Int) -> Bool? {
        guard place + 2 < end, units[place] == UInt16(ascii: "["),
              units[place + 2] == UInt16(ascii: "]") else { return nil }
        guard place + 3 == end || units[place + 3].isBlank else { return nil }
        switch units[place + 1] {
        case UInt16(ascii: " "): return false
        case UInt16(ascii: "x"), UInt16(ascii: "X"): return true
        default: return nil
        }
    }

    /// Leaves the items that a line starting at this column is not a part of. Returns the last one it left.
    private mutating func leaveItems(at columns: Int) -> ScanState.Item? {
        var left: ScanState.Item?
        while let last = state.items.last, columns < last.indent + 2 { left = state.items.removeLast() }
        return left
    }

    /// The same for a line that is no list item itself. Returns how many items it stands in.
    private mutating func enter(_ columns: Int) -> Int {
        _ = leaveItems(at: columns)
        return state.items.count
    }

    // MARK: White space and quotes

    /// Reads `> ` as often as it is there. A `>` without a space counts only where a quote goes on, so that typing one
    /// changes nothing yet.
    @discardableResult
    private mutating func readQuotes(atMost most: Int = .max) -> Int {
        var depth = 0
        while depth < most {
            var mark = place
            while mark < end, mark - place < 3, units[mark] == 0x20 { mark += 1 }
            guard mark < end, units[mark] == UInt16(ascii: ">") else { break }
            if mark + 1 == end {
                guard state.quoteDepth > depth || depth > 0 else { break }
                place = mark + 1
            } else if units[mark + 1].isBlank {
                place = mark + 2
            } else if units[mark + 1] == UInt16(ascii: ">") {
                place = mark + 1
            } else {
                break
            }
            depth += 1
        }
        return depth
    }

    /// The width of the white space from `place` on, and where it ends.
    private func indentation() -> (columns: Int, content: Int) {
        var (column, content) = (0, place)
        while content < end, units[content].isBlank {
            column = Self.column(after: units[content], at: column)
            content += 1
        }
        return (column, content)
    }

    static func column(after unit: UInt16, at column: Int) -> Int {
        unit == 0x09 ? (column / 4 + 1) * 4 : column + 1
    }

    private func skipBlanks(from place: Int) -> Int {
        var place = place
        while place < end, units[place].isBlank { place += 1 }
        return place
    }
}
