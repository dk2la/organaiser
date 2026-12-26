/// Lists: what the next item starts with, how deep an item is, and ticking checkboxes.
extension MarkdownDocument {
    /// The mark of an item without the white space around it: `-`, `12.`; with one space behind it.
    func itemMark(in index: Int) -> Range<Int> {
        let line = lines[index]
        var start = line.start + quotePrefix(of: index).count
        while start < line.contentStart, units[start].isBlank { start += 1 }
        var end = start
        while end < line.contentStart, !units[end].isBlank { end += 1 }
        return start..<min(end + 1, line.contentStart)
    }

    /// The marks that a new line after this one starts with: a list goes on, and a quote and a heading end.
    func nextItem(after index: Int) -> String {
        let line = lines[index]
        guard line.kind.isListItem else {
            // A further line of an item ends with it too.
            guard line.kind == .text, line.level > 0 else { return "" }
            let item = lines[..<index].lastIndex { $0.kind.isListItem && $0.level == line.level - 1 }
            return item.map(nextItem) ?? ""
        }
        let mark = itemMark(in: index)
        let start = string(line.start..<mark.lowerBound)
        switch line.kind {
        case .numbered(let number, let delimiter): return start + "\(number + 1)\(delimiter) "
        case .checkbox: return start + newNumber(string(mark)) + "[ ] "
        default: return start + string(mark.lowerBound..<line.contentStart)
        }
    }

    /// `1. [ ] ` counts too.
    private func newNumber(_ mark: String) -> String {
        guard let number = Int(mark.prefix(while: \.isNumber)) else { return mark }
        return "\(number + 1)" + mark.drop(while: \.isNumber)
    }

    /// Ticks every checkbox of the selection; when all are ticked, takes the ticks away.
    func ticking(_ selection: Range<Int>) -> TextEdit? {
        let range = shownLine(at: selection.lowerBound)...max(
            shownLine(at: selection.lowerBound), shownLine(at: selection.upperBound))
        var boxes = range.filter { lines[$0].kind.isCheckbox }
        if boxes.isEmpty, let item = lines[...range.lowerBound].lastIndex(where: { $0.kind.isListItem }),
           lines[item].kind.isCheckbox, lines[range.lowerBound].level > lines[item].level {
            boxes = [item]  // In a further line of its text.
        }
        let isDone = !boxes.allSatisfy { lines[$0].kind == .checkbox(isDone: true) }
        return ticking(boxes, isDone: isDone, selection: selection)
    }

    /// Ticks or unticks the checkbox of a line.
    public func ticking(line index: Int, keeping selection: Range<Int>) -> TextEdit? {
        guard case .checkbox(let isDone) = lines[index].kind else { return nil }
        return ticking([index], isDone: !isDone, selection: selection)
    }

    private func ticking(_ boxes: [Int], isDone: Bool, selection: Range<Int>) -> TextEdit? {
        let places = boxes.compactMap { index in
            lines[index].range.first { units[$0] == UInt16(ascii: "[") }.map { $0 + 1 }
        }
        guard let first = places.first, let last = places.last else { return nil }
        var new = Array(units[first...last])
        for place in places { new[place - first] = isDone ? UInt16(ascii: "x") : UInt16(ascii: " ") }
        return TextEdit(first..<(last + 1), String(decoding: new, as: UTF16.self), selection: selection)
    }

    // MARK: Depth

    /// Tab: the items of the selection go into the one above them, with everything in them.
    func indenting(_ selection: Range<Int>) -> TextEdit? {
        guard let range = items(in: selection), range.lowerBound > 0 else { return nil }
        let line = lines[range.lowerBound]
        // The item it goes into is the one before it on the same depth.
        let above = lines[..<range.lowerBound].lastIndex { $0.kind.isListItem && $0.level <= line.level }
        guard let above, lines[above].level == line.level,
              lines[above..<range.lowerBound].allSatisfy({ $0.kind != .text || $0.level > 0 || $0.length == 0 })
        else { return nil }
        let width = usesTabs(range.lowerBound) ? "\t" : String(repeating: " ", count: itemMark(in: above).count)
        let hasSibling = lines[above..<range.lowerBound].contains { $0.kind.isListItem && $0.level == line.level + 1 }
        return changingIndent(of: range, selection: selection, number: hasSibling ? nil : 1) { width + $0 }
    }

    /// Shift-Tab, and Return in an empty item that is in another one.
    func outdenting(_ selection: Range<Int>) -> TextEdit? {
        guard let range = items(in: selection) else { return nil }
        let line = lines[range.lowerBound]
        guard line.level > 0,
              let parent = lines[..<range.lowerBound].lastIndex(where: {
                  $0.kind.isListItem && $0.level == line.level - 1
              }) else { return nil }
        let surplus = max(1, indent(of: range.lowerBound).count - indent(of: parent).count)
        var number: Int?
        if case .numbered(let before, _) = lines[parent].kind { number = before + 1 }
        return changingIndent(of: range, selection: selection, number: number) { String($0.dropFirst(surplus)) }
    }

    /// The lines of the items in the selection, with what is in the last one; nil when there is something else.
    private func items(in selection: Range<Int>) -> Range<Int>? {
        let first = line(at: settled(selection.lowerBound))
        var end = max(first, line(at: settled(selection.upperBound))) + 1
        guard lines[first].kind.isListItem, lines[first..<end].allSatisfy({ $0.kind.isListItem || $0.level > 0 }) else {
            return nil
        }
        while end < lines.count, lines[end].level > lines[first].level { end += 1 }
        return first..<end
    }

    private func indent(of index: Int) -> Range<Int> {
        let start = lines[index].start + quotePrefix(of: index).count
        return start..<max(start, start + units[start..<lines[index].end].prefix(while: \.isBlank).count)
    }

    private func usesTabs(_ index: Int) -> Bool {
        units[lines[index].start] == 0x09
            || lines.contains { $0.kind.isListItem && $0.level > 0 && units[$0.start] == 0x09 }
    }

    /// - Parameter number: the new number of the first item, if that has one.
    private func changingIndent(
        of range: Range<Int>, selection: Range<Int>, number: Int?, _ change: (String) -> String
    ) -> TextEdit? {
        let whole = lines[range.lowerBound].start..<lines[range.upperBound - 1].end
        var text = ""
        var ends = (selection.lowerBound, selection.upperBound)
        for index in range {
            let line = lines[index]
            var indent = indent(of: index)
            var new = change(string(indent))
            if let number, index == range.lowerBound, case .numbered = line.kind {
                let digits = units[indent.upperBound..<line.end].prefix { $0.isDigit }.count
                indent = indent.lowerBound..<(indent.upperBound + digits)
                new += String(number)
            }
            let growth = new.utf16.count - indent.count
            if line.contentStart <= selection.lowerBound { ends.0 += growth }
            if line.contentStart <= selection.upperBound { ends.1 += growth }
            text += string(line.start..<indent.lowerBound) + new + string(indent.upperBound..<line.end)
            if index < range.upperBound - 1 { text += string(line.end..<line.next) }
        }
        let start = min(ends.0, ends.1)
        return TextEdit(whole, text, selection: start..<max(start, ends.1))
    }
}
