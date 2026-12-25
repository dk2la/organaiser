import Foundation

/// Where the cursor can be. Marks are not shown, so several places in the text are one place on the screen.
extension MarkdownDocument {
    /// A code block by the indices of its lines. One that is not closed goes on to the end of the text.
    public struct CodeBlock: Hashable, Sendable {
        public let opening: Int
        /// Empty when there is nothing between the backticks.
        public let content: Range<Int>
        public let closing: Int?
    }

    public func codeBlock(at index: Int) -> CodeBlock? {
        var opening = index
        switch lines[index].kind {
        case .code: while opening > 0, lines[opening].kind == .code { opening -= 1 }
        case .fence(opens: false):
            opening -= 1
            while opening > 0, lines[opening].kind == .code { opening -= 1 }
        case .fence(opens: true): break
        default: return nil
        }
        var end = opening + 1
        while end < lines.count, lines[end].kind == .code { end += 1 }
        let isClosed = end < lines.count && lines[end].kind == .fence(opens: false)
        return CodeBlock(opening: opening, content: (opening + 1)..<end, closing: isClosed ? end : nil)
    }

    /// Whether the cursor can be in a line. The backticks around code are only a part of the block.
    public func isReachable(_ index: Int) -> Bool {
        switch lines[index].kind {
        case .fence(opens: true): index + 1 == lines.count || lines[index + 1].kind != .code
        case .fence(opens: false): false
        default: true
        }
    }

    /// The marks in a line that are not shown, in their order.
    public func hiddenRanges(in index: Int) -> [Range<Int>] {
        let line = lines[index]
        let prefix = line.prefix > 0 ? [line.start..<line.contentStart] : []
        return prefix + line.marks.map { $0.range.moved(by: line.start) }
    }

    /// Whether the break after a line is seen: the backticks around code have no line of their own.
    private func showsBreak(after index: Int) -> Bool {
        guard index + 1 < lines.count else { return false }
        if lines[index + 1].kind == .fence(opens: false) { return false }
        return lines[index].kind != .fence(opens: true) || lines[index + 1].kind != .code
    }

    /// The parts of a range that are seen, line breaks included.
    func shown(in range: Range<Int>) -> [Range<Int>] {
        guard !range.isEmpty else { return [] }
        var result: [Range<Int>] = []
        for index in line(at: range.lowerBound)...line(at: range.upperBound) {
            let line = lines[index]
            var place = line.contentStart
            for mark in line.marks {
                result.append(place..<max(place, line.start + mark.range.lowerBound))
                place = line.start + mark.range.upperBound
            }
            result.append(place..<max(place, line.end))
            if showsBreak(after: index) { result.append(line.end..<line.next) }
        }
        return result.map { $0.clamped(to: range) }.filter { !$0.isEmpty }
    }

    public func showsAnything(in range: Range<Int>) -> Bool { !shown(in: range).isEmpty }

    /// What is seen of a range.
    public func shownText(in range: Range<Int>) -> String { shown(in: range).map(string).joined() }

    // MARK: Places for the cursor

    /// The line on whose text a place is shown.
    func shownLine(at place: Int) -> Int {
        let index = line(at: place)
        guard !isReachable(index), let block = codeBlock(at: index) else { return index }
        if index == block.opening { return block.content.lowerBound }
        return block.content.last ?? block.opening
    }

    /// The marks and other hidden characters around a place in a line, as one range.
    private func hiddenRun(around place: Int, in line: MarkdownLine) -> Range<Int> {
        var (low, high) = (place, place)
        for mark in line.marks.reversed() where line.start + mark.range.upperBound == low {
            low = line.start + mark.range.lowerBound
        }
        for mark in line.marks where line.start + mark.range.lowerBound == high {
            high = line.start + mark.range.upperBound
        }
        return low..<high
    }

    /// The places in a line that look like this one but differ in what typing there does, in their order: mostly one.
    /// Typing after a formatted word goes on in its format, after a link it does not. Code has a margin, so there the
    /// cursor can be on both sides of it.
    func stops(around place: Int) -> [Int] {
        let line = lines[shownLine(at: place)]
        let run = hiddenRun(around: inside(place, line), in: line)
        var main = run.lowerBound
        var sides: Set<Int> = []
        for mark in line.marks {
            let range = mark.range.moved(by: line.start)
            guard range.lowerBound >= run.lowerBound, range.upperBound <= run.upperBound else { continue }
            let kind = line.spans[mark.span].kind
            if kind == .code { sides.formUnion([range.lowerBound, range.upperBound]) }
            if kind.isLink, !mark.opens { main = range.upperBound }
            if mark.opens, kind.isEmphasis, main == range.lowerBound, run.lowerBound == line.contentStart {
                main = range.upperBound
            }
        }
        return Array(sides.union([main])).sorted()
    }

    /// Out of the marks at the start of a line, and out of the middle of a mark.
    private func inside(_ place: Int, _ line: MarkdownLine) -> Int {
        let place = min(max(place, line.contentStart), line.end)
        let inLine = place - line.start
        let mark = line.marks.first { $0.range.lowerBound < inLine && inLine < $0.range.upperBound }
        if let mark { return line.start + mark.range.lowerBound }
        // Not in the middle of an emoji either.
        let isInPair = place > line.contentStart && place < line.end && UTF16.isTrailSurrogate(units[place])
            && UTF16.isLeadSurrogate(units[place - 1])
        return isInPair ? place - 1 : place
    }

    /// The best place for a cursor that was put here with the mouse or a key.
    public func stop(near place: Int) -> Int {
        let inside = inside(place, lines[shownLine(at: place)])
        return stops(around: inside).min { abs($0 - inside) < abs($1 - inside) } ?? inside
    }

    /// The place itself, unless the cursor cannot be there: in a mark, before the text of a line, or at backticks.
    public func settled(_ place: Int) -> Int {
        let index = line(at: min(max(place, 0), units.count))
        guard isReachable(index) else {
            let shown = shownLine(at: place)
            return index < shown ? lines[shown].contentStart : lines[shown].end
        }
        return inside(place, lines[index])
    }

    /// Whether two places look the same and typing does the same there.
    public func isSamePlace(_ one: Int, _ other: Int) -> Bool {
        !showsAnything(in: min(one, other)..<max(one, other)) && stop(near: one) == stop(near: other)
    }

    /// The next place to the right; the same one at the end.
    public func place(after place: Int) -> Int {
        let place = settled(place)
        if let next = stops(around: place).first(where: { $0 > place }) { return next }
        guard let next = nextShown(from: place) else { return place }
        return stops(around: next.lowerBound + firstCharacter(in: next)).first ?? place
    }

    /// The next place to the left; the same one at the start.
    public func place(before place: Int) -> Int {
        let place = settled(place)
        if let next = stops(around: place).last(where: { $0 < place }) { return next }
        var index = line(at: place)
        var next = shown(in: lines[index].start..<place).last
        while next == nil, index > 0 {
            index -= 1
            next = shown(in: lines[index].start..<lines[index].next).last
        }
        guard let next else { return place }
        return stops(around: next.upperBound - lastCharacter(in: next)).last ?? place
    }

    /// The first part of the text after a place that is seen.
    func nextShown(from place: Int) -> Range<Int>? {
        let index = line(at: place)
        if let next = shown(in: place..<lines[index].next).first { return next }
        return lines[(index + 1)...].lazy.compactMap { self.shown(in: $0.start..<$0.next).first }.first
    }

    /// How many units the first character has: a letter may have accents, and an emoji is long.
    func firstCharacter(in range: Range<Int>) -> Int {
        string(range.lowerBound..<min(range.upperBound, range.lowerBound + 64)).first?.utf16.count ?? 0
    }

    func lastCharacter(in range: Range<Int>) -> Int {
        let start = max(range.lowerBound, range.upperBound - 64)
        return string(start..<range.upperBound).last?.utf16.count ?? 0
    }
}

extension Range<Int> {
    func moved(by distance: Int) -> Range<Int> { (lowerBound + distance)..<(upperBound + distance) }
}
