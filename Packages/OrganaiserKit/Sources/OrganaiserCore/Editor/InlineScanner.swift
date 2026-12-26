import Foundation

/// Finds what is formatted within a line, by the rules of CommonMark with three exceptions, which keep marks from
/// showing up in a text that is being written: `**` and `*` may also end between a sign and a letter (`**Note:**text`),
/// an asterisk between two digits is a multiplication, and an address is a link by itself.
struct InlineScanner {
    private let units: [UInt16]
    private let end: Int
    private let base: Int
    private var place: Int
    private var spans: [InlineSpan] = []
    private var delimiters: [Delimiter] = []
    private var brackets: [Bracket] = []

    /// A run of `*`, `_` or `~`, of which the marks that were used up are gone.
    private struct Delimiter {
        let mark: UInt16
        let length: Int
        var start: Int
        var end: Int
        var canOpen: Bool
        var canClose: Bool
        var count: Int { end - start }
        var isUsed: Bool { start == end }
    }

    private struct Bracket {
        let place: Int
        let isImage: Bool
        /// How many delimiters there were before it.
        let delimiters: Int
        var isActive = true
    }

    /// - Parameter base: where the line starts, from which the places in the result count.
    static func spans(in units: [UInt16], _ range: Range<Int>, from base: Int) -> [InlineSpan] {
        guard units[range].contains(where: { Self.special.contains($0) }) else { return [] }
        var scanner = InlineScanner(units: units, end: range.upperBound, base: base, place: range.lowerBound)
        scanner.scan()
        // The outer one first.
        return scanner.spans.sorted {
            ($0.range.lowerBound, -$0.range.upperBound) < ($1.range.lowerBound, -$1.range.upperBound)
        }
    }

    private init(units: [UInt16], end: Int, base: Int, place: Int) {
        (self.units, self.end, self.base, self.place) = (units, end, base, place)
    }

    private static let special: Set<UInt16> = Set("*_~`[\\<:".utf16)

    private mutating func scan() {
        let start = place
        while place < end {
            let unit = units[place]
            switch unit {
            case UInt16(ascii: "\\"): readEscape()
            case UInt16(ascii: "`"): readCode()
            case UInt16(ascii: "*"), UInt16(ascii: "_"), UInt16(ascii: "~"): readDelimiter(lineStart: start)
            case UInt16(ascii: "["): open(isImage: false)
            case UInt16(ascii: "!") where next(is: "["):
                place += 1
                open(isImage: true)
            case UInt16(ascii: "]"): closeBracket()
            case UInt16(ascii: "<"): readTag()
            case UInt16(ascii: "h") where place == start || !Self.isWord(units[place - 1]): readAddress()
            default: place += 1
            }
        }
        pairDelimiters(from: 0)
    }

    private mutating func add(_ kind: InlineSpan.Kind, _ range: Range<Int>, content: Range<Int>) {
        spans.append(InlineSpan(
            kind: kind, range: (range.lowerBound - base)..<(range.upperBound - base),
            content: (content.lowerBound - base)..<(content.upperBound - base)))
    }

    private func next(is mark: Unicode.Scalar) -> Bool { place + 1 < end && units[place + 1] == UInt16(ascii: mark) }

    // MARK: Escapes, code and addresses

    private mutating func readEscape() {
        guard place + 1 < end, Self.isASCIIPunctuation(units[place + 1]) else {
            place += 1
            return
        }
        add(.escape, place..<(place + 2), content: (place + 1)..<(place + 2))
        place += 2
    }

    private mutating func readCode() {
        let start = place
        let count = units[start..<end].prefix { $0 == UInt16(ascii: "`") }.count
        place += count
        var search = place
        while search < end {
            guard units[search] == UInt16(ascii: "`") else {
                search += 1
                continue
            }
            let length = units[search..<end].prefix { $0 == UInt16(ascii: "`") }.count
            if length == count {
                var content = place..<search
                // One space on both sides only keeps backticks in the code away from the marks.
                if content.count > 2, units[content.lowerBound] == 0x20, units[content.upperBound - 1] == 0x20,
                   units[content].contains(where: { $0 != 0x20 }) {
                    content = (content.lowerBound + 1)..<(content.upperBound - 1)
                }
                add(.code, start..<(search + length), content: content)
                place = search + length
                return
            }
            search += length
        }
    }

    /// `<https://…>`, or a tag of HTML, whose attributes are no Markdown.
    private mutating func readTag() {
        guard place + 1 < end, let close = units[place..<end].firstIndex(of: UInt16(ascii: ">")) else {
            place += 1
            return
        }
        let inside = (place + 1)..<close
        let first = units[place + 1]
        if let address = Self.address(units[inside]), !inside.isEmpty {
            add(.link(address), place..<(close + 1), content: inside)
            place = close + 1
        } else if Self.isLetter(first) || first == UInt16(ascii: "/") || first == UInt16(ascii: "!") {
            place = close + 1
        } else {
            place += 1
        }
    }

    private static func address(_ text: ArraySlice<UInt16>) -> String? {
        guard !text.contains(where: { $0.isBlank }) else { return nil }
        let string = String(decoding: text, as: UTF16.self)
        if string.wholeMatch(of: /[A-Za-z][A-Za-z0-9+.\-]{1,31}:.+/) != nil { return string }
        return string.wholeMatch(of: /[^@:\/]+@[^@:\/]+\.[^@:\/]+/) == nil ? nil : "mailto:" + string
    }

    private mutating func readAddress() {
        let rest = units[place..<end]
        guard ["https://", "http://"].contains(where: { rest.starts(with: $0.utf16) && rest.count > $0.utf16.count })
        else {
            place += 1
            return
        }
        var stop = rest.firstIndex { $0.isBlank || $0 == UInt16(ascii: "<") || $0 == UInt16(ascii: ">") } ?? end
        // Signs at its end belong to the sentence; so does a bracket that was not opened in it.
        while stop > place, let last = Unicode.Scalar(units[stop - 1]) {
            let unopened = last == ")" && units[place..<stop].filter { $0 == UInt16(ascii: ")") }.count
                > units[place..<stop].filter { $0 == UInt16(ascii: "(") }.count
            guard unopened || ".,:;!?'\"*_~]".unicodeScalars.contains(last) else { break }
            stop -= 1
        }
        add(.link(String(decoding: units[place..<stop], as: UTF16.self)), place..<stop, content: place..<stop)
        place = stop
    }

    // MARK: Links

    private mutating func open(isImage: Bool) {
        brackets.append(Bracket(place: place, isImage: isImage, delimiters: delimiters.count))
        place += 1
    }

    private mutating func closeBracket() {
        let close = place
        place += 1
        guard let bracket = brackets.popLast(), bracket.isActive, let target = target(from: place) else { return }
        place = target.end
        // Images are not shown, so they stay as they are written, and nothing in them is formatted.
        delimiters.removeSubrange(bracket.isImage ? bracket.delimiters..<delimiters.count : 0..<0)
        guard !bracket.isImage else {
            spans.removeAll { $0.range.lowerBound > bracket.place - base }
            return
        }
        guard units[(bracket.place + 1)..<close].contains(where: { !$0.isBlank }) else { return }
        pairDelimiters(from: bracket.delimiters)
        // An address in the text of a link is no link of its own.
        spans.removeAll { $0.kind.isLink && $0.range.lowerBound > bracket.place - base }
        add(.link(target.address), bracket.place..<target.end, content: (bracket.place + 1)..<close)
        for index in brackets.indices where !brackets[index].isImage { brackets[index].isActive = false }
    }

    /// `(https://…)` or `(<https://…> "title")` after the text of a link.
    private func target(from start: Int) -> (address: String, end: Int)? {
        guard start < end, units[start] == UInt16(ascii: "(") else { return nil }
        var place = skipBlanks(from: start + 1)
        var address = place..<place
        if place < end, units[place] == UInt16(ascii: "<") {
            guard let close = units[place..<end].firstIndex(of: UInt16(ascii: ">")) else { return nil }
            address = (place + 1)..<close
            place = close + 1
        } else {
            var depth = 0
            while place < end, !units[place].isBlank {
                if units[place] == UInt16(ascii: "(") { depth += 1 }
                if units[place] == UInt16(ascii: ")") {
                    if depth == 0 { break }
                    depth -= 1
                }
                place += units[place] == UInt16(ascii: "\\") && place + 1 < end ? 2 : 1
            }
            address = address.lowerBound..<min(place, end)
        }
        place = skipBlanks(from: min(place, end))
        if place < end, units[place] == UInt16(ascii: "\"") || units[place] == UInt16(ascii: "'") {
            guard let close = units[(place + 1)..<end].firstIndex(of: units[place]) else { return nil }
            place = skipBlanks(from: close + 1)
        }
        guard place < end, units[place] == UInt16(ascii: ")"), !address.isEmpty else { return nil }
        return (String(decoding: units[address], as: UTF16.self), place + 1)
    }

    private func skipBlanks(from place: Int) -> Int {
        var place = place
        while place < end, units[place].isBlank { place += 1 }
        return place
    }
}

// MARK: - Emphasis

extension InlineScanner {
    private mutating func readDelimiter(lineStart: Int) {
        let (start, mark) = (place, units[place])
        while place < end, units[place] == mark { place += 1 }
        if mark == UInt16(ascii: "~"), place - start != 2 { return }
        let before = start > lineStart ? Self.scalar(before: start, in: units) : " "
        let after = place < end ? Self.scalar(at: place, in: units) : " "
        let (blankBefore, blankAfter) = (Self.isBlank(before), Self.isBlank(after))
        let (signBefore, signAfter) = (Self.isSign(before), Self.isSign(after))
        var opens = !blankAfter && (!signAfter || blankBefore || signBefore)
        var closes = !blankBefore && (!signBefore || blankAfter || signAfter)
        if mark == UInt16(ascii: "_") {
            (opens, closes) = (opens && (!closes || signBefore), closes && (!opens || signAfter))
        } else {
            opens = opens || (!blankAfter && "([{«“\"'".unicodeScalars.contains(after))
            closes = closes || (!blankBefore && ".,:;!?…)]}»”\"'%".unicodeScalars.contains(before))
            if place - start == 1, mark == UInt16(ascii: "*"), before.properties.numericType != nil,
               after.properties.numericType != nil { return }
        }
        guard opens || closes else { return }
        delimiters.append(Delimiter(
            mark: mark, length: place - start, start: start, end: place, canOpen: opens, canClose: closes))
    }

    /// Pairs the delimiters after the first `bottom` ones and drops them all.
    private mutating func pairDelimiters(from bottom: Int) {
        var closer = bottom
        while closer < delimiters.count {
            guard delimiters[closer].canClose, !delimiters[closer].isUsed,
                  let opener = (bottom..<closer).last(where: { matches($0, closer) }) else {
                closer += 1
                continue
            }
            let used = min(2, delimiters[opener].count, delimiters[closer].count)
            let inside = delimiters[opener].end..<delimiters[closer].start
            let kind: InlineSpan.Kind = switch delimiters[closer].mark {
            case UInt16(ascii: "~"): .strikethrough
            default: used == 2 ? .bold : .italic
            }
            add(kind, (inside.lowerBound - used)..<(inside.upperBound + used), content: inside)
            delimiters[opener].end -= used
            delimiters[closer].start += used
            delimiters.removeSubrange((opener + 1)..<closer)
            closer = opener + 1
        }
        delimiters.removeSubrange(bottom...)
    }

    private func matches(_ opener: Int, _ closer: Int) -> Bool {
        let (first, second) = (delimiters[opener], delimiters[closer])
        guard first.mark == second.mark, first.canOpen, !first.isUsed else { return false }
        guard first.canClose || second.canOpen else { return true }
        // CommonMark's rule for runs that could be either.
        return !(first.length + second.length).isMultiple(of: 3)
            || (first.length.isMultiple(of: 3) && second.length.isMultiple(of: 3))
    }

    // MARK: Characters

    private static func scalar(at place: Int, in units: [UInt16]) -> Unicode.Scalar {
        var decoder = UTF16()
        var iterator = units[place..<min(place + 2, units.count)].makeIterator()
        if case .scalarValue(let scalar) = decoder.decode(&iterator) { return scalar }
        return "a"
    }

    private static func scalar(before place: Int, in units: [UInt16]) -> Unicode.Scalar {
        let isPair = place >= 2 && UTF16.isTrailSurrogate(units[place - 1])
        return scalar(at: place - (isPair ? 2 : 1), in: units)
    }

    private static func isBlank(_ scalar: Unicode.Scalar) -> Bool { scalar.properties.isWhitespace }

    private static func isSign(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation, .initialPunctuation,
             .finalPunctuation, .otherPunctuation, .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol: true
        default: false
        }
    }

    private static func isASCIIPunctuation(_ unit: UInt16) -> Bool {
        (0x21...0x2F).contains(unit) || (0x3A...0x40).contains(unit) || (0x5B...0x60).contains(unit)
            || (0x7B...0x7E).contains(unit)
    }

    private static func isLetter(_ unit: UInt16) -> Bool {
        (0x41...0x5A).contains(unit) || (0x61...0x7A).contains(unit)
    }

    private static func isWord(_ unit: UInt16) -> Bool {
        isLetter(unit) || unit.isDigit || (unit > 0x7F && Unicode.Scalar(unit)?.properties.isAlphabetic == true)
    }
}
