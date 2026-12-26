import Foundation

/// Bold, italic and links with a key: the marks around the selection.
extension MarkdownDocument {
    /// Makes the selection bold or italic, or takes that away when all of it is.
    func toggling(_ kind: InlineSpan.Kind, in selection: Range<Int>) -> TextEdit? {
        let ranges = formattable(selection)
        guard !ranges.isEmpty else { return leaving(kind, at: selection.lowerBound) }
        let isFormatted = isFormatted(ranges, as: kind)
        let mark = kind == .bold ? "**" : "*"
        return rewriting(ranges) { index, range in
            let old = spans(in: index).filter {
                $0.kind == kind && $0.content.lowerBound <= range.upperBound
                    && $0.content.upperBound >= range.lowerBound
            }
            var parts: [Range<Int>]
            if isFormatted {
                parts = old.flatMap {
                    [$0.content.lowerBound..<max($0.content.lowerBound, range.lowerBound),
                     min($0.content.upperBound, range.upperBound)..<$0.content.upperBound]
                }
            } else {
                let all = old.map(\.content) + [range]
                parts = [(all.map(\.lowerBound).min() ?? 0)..<(all.map(\.upperBound).max() ?? 0)]
            }
            parts = parts.flatMap { nested($0, in: index, ignoring: old) }
            return Rewriting(removed: old, added: parts.map { Addition(range: $0, opening: mark, closing: mark) })
        }
    }

    private func isFormatted(_ ranges: [(index: Int, range: Range<Int>)], as kind: InlineSpan.Kind) -> Bool {
        ranges.allSatisfy { index, range in
            let formatted = spans(in: index).filter { $0.kind == kind }.map(\.content)
            return shown(in: range).allSatisfy { part in
                part.allSatisfy { place in units[place].isBlank || formatted.contains { $0.contains(place) } }
            }
        }
    }

    /// Whether all of the selection is bold or italic; for a cursor, whether what is typed there becomes it.
    func isFormatted(_ selection: Range<Int>, as kind: InlineSpan.Kind) -> Bool {
        let ranges = formattable(selection)
        guard ranges.isEmpty else { return isFormatted(ranges, as: kind) }
        let cursor = selection.lowerBound
        return spans(in: line(at: cursor)).contains {
            $0.kind == kind && $0.content.lowerBound <= cursor && cursor <= $0.content.upperBound
        }
    }

    /// Without a selection: at the end of a bold text the cursor goes behind it.
    private func leaving(_ kind: InlineSpan.Kind, at cursor: Int) -> TextEdit? {
        spans(in: line(at: cursor)).first { $0.kind == kind && $0.content.upperBound == cursor }
            .map { TextEdit(cursor: $0.range.upperBound) }
    }

    // MARK: Links

    /// The link at the cursor or in the selection.
    public func link(at selection: Range<Int>) -> (address: String, range: Range<Int>)? {
        for span in spans(in: line(at: selection.lowerBound)) {
            if case .link(let address) = span.kind, span.range.lowerBound <= selection.lowerBound,
               selection.upperBound <= span.range.upperBound { return (address, span.content) }
        }
        return nil
    }

    func linking(_ selection: Range<Int>, to typed: String) -> TextEdit? {
        let address = Self.address(typed)
        let closing = address.map { "](\($0))" } ?? ""
        if selection.isEmpty || link(at: selection) != nil,
           let old = spans(in: line(at: selection.lowerBound)).last(where: {
               $0.kind.isLink && $0.range.lowerBound <= selection.lowerBound
                   && selection.upperBound <= $0.range.upperBound
           }) {
            guard address != nil || !old.opening.isEmpty else { return nil }
            let text = (address == nil ? "" : "[") + string(old.content) + closing
            let start = old.range.lowerBound + (address == nil ? 0 : 1)
            return TextEdit(old.range, text, selection: start..<(start + old.content.count))
        }
        guard !selection.isEmpty else {
            guard let address else { return nil }
            let place = settled(selection.lowerBound)
            guard ![.title, .code].contains(lines[line(at: place)].kind) else { return nil }
            let shown = typed.trimmingCharacters(in: .whitespaces)
            let text = shown == address ? address : "[\(shown)\(closing)"
            return TextEdit(place..<place, text, cursor: place + text.utf16.count)
        }
        return rewriting(formattable(selection)) { index, range in
            let old = spans(in: index).filter { $0.kind.isLink && $0.range.overlaps(range) && !$0.opening.isEmpty }
            guard address != nil else { return Rewriting(removed: old, added: []) }
            // All of a bold word that is partly selected, because marks cannot cross.
            var whole = trimmed(range)
            for span in spans(in: index) where !old.contains(span) {
                let isInside = span.content.clamped(to: whole) == whole
                if span.range.overlaps(whole), !isInside || span.kind == .code {
                    whole = min(whole.lowerBound, span.range.lowerBound)..<max(whole.upperBound, span.range.upperBound)
                }
            }
            return Rewriting(removed: old, added: [Addition(range: whole, opening: "[", closing: closing)])
        }
    }

    /// What the user typed as an address that a browser understands; nil when there is nothing.
    static func address(_ typed: String) -> String? {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        var address = text
        if text.wholeMatch(of: /[A-Za-z][A-Za-z0-9+.\-]*:.*/) == nil {
            address = (text.contains("@") && !text.contains("/") ? "mailto:" : "https://") + text
        }
        for (sign, code) in [" ": "%20", "(": "%28", ")": "%29", "<": "%3C", ">": "%3E"] {
            address = address.replacingOccurrences(of: sign, with: code)
        }
        return address
    }

    // MARK: Marks around parts of lines

    private struct Addition {
        var range: Range<Int>
        var opening: String
        var closing: String
    }

    private struct Rewriting {
        /// The spans that lose their marks.
        var removed: [AbsoluteSpan]
        var added: [Addition]
    }

    /// The parts of the selection, line by line, that can be formatted.
    private func formattable(_ selection: Range<Int>) -> [(index: Int, range: Range<Int>)] {
        (line(at: selection.lowerBound)...line(at: selection.upperBound)).compactMap { index in
            let line = lines[index]
            if [.title, .code, .rule, .fence(opens: true), .fence(opens: false)].contains(line.kind) { return nil }
            let part = trimmed(selection.clamped(to: line.content))
            return showsAnything(in: part) ? (index, part) : nil
        }
    }

    /// Without white space at both ends, next to which marks do not work.
    private func trimmed(_ range: Range<Int>) -> Range<Int> {
        var (low, high) = (range.lowerBound, range.upperBound)
        while low < high, units[low].isBlank { low += 1 }
        while high > low, units[high - 1].isBlank { high -= 1 }
        return low..<high
    }

    /// The parts of a range that marks can stand around without crossing those of other spans.
    private func nested(_ range: Range<Int>, in index: Int, ignoring old: [AbsoluteSpan]) -> [Range<Int>] {
        let range = trimmed(range)
        guard showsAnything(in: range) else { return [] }
        for span in spans(in: index) where !old.contains(span) && span.range.overlaps(range) {
            let isInside = span.content.lowerBound <= range.lowerBound && range.upperBound <= span.content.upperBound
            let isAround = range.lowerBound <= span.range.lowerBound && span.range.upperBound <= range.upperBound
            if span.kind == .code || span.kind == .escape {
                if isAround { continue }
                let whole = min(range.lowerBound, span.range.lowerBound)..<max(range.upperBound, span.range.upperBound)
                return nested(whole, in: index, ignoring: old + [span])
            }
            if isInside || isAround { continue }
            // Before it, in it and after it.
            let parts = [range.lowerBound..<max(range.lowerBound, span.range.lowerBound),
                         span.content.clamped(to: range),
                         min(range.upperBound, span.range.upperBound)..<range.upperBound]
            return parts.flatMap { nested($0, in: index, ignoring: old) }
        }
        return [range]
    }

    /// Writes the lines again with other marks. What was selected stays selected.
    private func rewriting(
        _ ranges: [(index: Int, range: Range<Int>)], _ change: (Int, Range<Int>) -> Rewriting
    ) -> TextEdit? {
        guard let first = ranges.first, let last = ranges.last else { return nil }
        let whole = lines[first.index].start..<lines[last.index].end
        var skipped: Set<Int> = []
        var opening: [Int: String] = [:]
        var closing: [Int: String] = [:]
        for (index, range) in ranges {
            let rewriting = change(index, range)
            for span in rewriting.removed {
                skipped.formUnion(span.opening)
                skipped.formUnion(span.closing)
            }
            for part in rewriting.added {
                opening[part.range.lowerBound, default: ""] += part.opening
                closing[part.range.upperBound, default: ""] = part.closing + closing[part.range.upperBound, default: ""]
            }
        }
        var new: [UInt16] = []
        var selection = (0, 0)
        for place in whole.lowerBound...whole.upperBound {
            if place == last.range.upperBound { selection.1 = new.count }
            new += (closing[place] ?? "").utf16
            new += (opening[place] ?? "").utf16
            if place == first.range.lowerBound { selection.0 = new.count }
            if place < whole.upperBound, !skipped.contains(place) { new.append(units[place]) }
        }
        let start = whole.lowerBound
        return TextEdit(
            whole, String(decoding: new, as: UTF16.self),
            selection: (start + selection.0)..<(start + max(selection.0, selection.1)))
    }
}
