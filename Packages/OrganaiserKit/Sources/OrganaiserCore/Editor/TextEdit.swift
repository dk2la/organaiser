/// A change of the text for one key, as the text view is to make it: what is replaced, and where the cursor is then.
public struct TextEdit: Hashable, Sendable {
    public var range: Range<Int>
    public var text: String
    /// The cursor or the selection after it.
    public var selection: Range<Int>
    /// Whether the text view would do the same by itself. It then may, and undoes a word typed letter by letter at
    /// once.
    public var isPlain = false
    /// The marks before the cursor that move behind the next word: after a space typed at the end of a bold text, that
    /// text may go on or not, and white space cannot be the last thing in it.
    var openMarks: Range<Int>?

    init(_ range: Range<Int>, _ text: String, cursor: Int) {
        (self.range, self.text, selection) = (range, text, cursor..<cursor)
    }

    init(_ range: Range<Int>, _ text: String, selection: Range<Int>) {
        (self.range, self.text, self.selection) = (range, text, selection)
    }

    /// Moves the cursor only.
    init(cursor: Int) { self.init(cursor..<cursor, "", cursor: cursor) }

    var changesText: Bool { !range.isEmpty || !text.isEmpty }
}

/// A key or another way to change the text.
public enum EditorKey: Hashable, Sendable {
    /// Typed or dictated.
    case text(String)
    case `return`
    /// Shift-Return: a new line in the same block.
    case lineBreak
    case backspace
    case forwardDelete
    /// Deletes the selection.
    case clear
    case tab
    case backTab
    case bold
    case italic
    /// Makes the selection a link to the address, or changes the link at the cursor. An empty one removes it.
    case link(String)
    /// Ticks the checkboxes in the selection, or takes the ticks away.
    case tick
    /// Makes the lines of the selection this kind of block, or text when they are that already.
    case block(BlockMenu.Entry)
    case paste(String)
}

extension MarkdownDocument {
    /// What a key does; nil when it does nothing here.
    public func edit(for key: EditorKey, at selection: Range<Int>) -> TextEdit? {
        guard var edit = rawEdit(for: key, at: selection).map(shortened) else { return nil }
        edit.isPlain = isPlain(edit, for: key, at: selection)
        return edit
    }

    private func rawEdit(for key: EditorKey, at selection: Range<Int>) -> TextEdit? {
        switch key {
        case .text(let text) where text.contains(where: \.isNewline), .paste(let text): pasting(text, over: selection)
        case .text(let text):
            overwriting(selection, with: text) ?? replacing(selection) { $0.typing(text, at: $1) }
        case .return: replacing(selection) { $0.splitting(at: $1) }
        case .lineBreak: replacing(selection) { $0.breakingLine(at: $1) }
        case .backspace, .forwardDelete, .clear: deletion(for: key, at: selection)
        default: change(for: key, at: selection)
        }
    }

    /// Text typed over a selection, or a corrected word, takes the format of what was there.
    private func overwriting(_ selection: Range<Int>, with text: String) -> TextEdit? {
        let index = line(at: selection.lowerBound)
        guard !selection.isEmpty, !text.contains(where: \.isWhitespace), lines[index].kind != .code,
              selection.lowerBound >= lines[index].contentStart, selection.upperBound <= lines[index].end,
              !hiddenRanges(in: index).contains(where: { $0.overlaps(selection) }) else { return nil }
        return TextEdit(selection, text, cursor: selection.lowerBound + text.utf16.count)
    }

    private func deletion(for key: EditorKey, at selection: Range<Int>) -> TextEdit? {
        guard selection.isEmpty else { return deleting(selection) }
        return switch key {
        case .backspace: deletingBackward(from: selection.lowerBound)
        case .forwardDelete: deletingForward(from: selection.lowerBound)
        default: nil
        }
    }

    /// The keys that change what kind of text it is.
    private func change(for key: EditorKey, at selection: Range<Int>) -> TextEdit? {
        switch key {
        case .tab: indenting(selection)
        case .backTab: outdenting(selection)
        case .bold: toggling(.bold, in: selection)
        case .italic: toggling(.italic, in: selection)
        case .link(let address): linking(selection, to: address)
        case .tick: ticking(selection)
        case .block(let entry): converting(selection, into: entry)
        default: nil
        }
    }

    /// Deletes the selection, does `next` at the cursor, and makes one change of both.
    func replacing(_ selection: Range<Int>, _ next: (MarkdownDocument, Int) -> TextEdit?) -> TextEdit? {
        guard !selection.isEmpty else { return next(self, settled(selection.lowerBound)) }
        guard let deletion = deleting(selection) else { return next(self, settled(selection.lowerBound)) }
        var copy = self
        copy.apply(deletion)
        guard let edit = next(copy, deletion.selection.lowerBound) else { return deletion }
        return combined(deletion, edit, after: copy)
    }

    /// Leaves out what the change puts back as it was.
    private func shortened(_ edit: TextEdit) -> TextEdit {
        let (old, new) = (units[edit.range], Array(edit.text.utf16))
        let most = min(old.count, new.count)
        var tail = 0
        while tail < most, old[old.endIndex - 1 - tail] == new[new.count - 1 - tail] { tail += 1 }
        while tail > 0, UTF16.isTrailSurrogate(new[new.count - tail]) { tail -= 1 }
        var head = 0
        while head < most - tail, old[old.startIndex + head] == new[head] { head += 1 }
        while head > 0, UTF16.isLeadSurrogate(new[head - 1]) { head -= 1 }
        var result = edit
        result.range = (edit.range.lowerBound + head)..<(edit.range.upperBound - tail)
        result.text = String(decoding: new[head..<(new.count - tail)], as: UTF16.self)
        return result
    }

    private func isPlain(_ edit: TextEdit, for key: EditorKey, at selection: Range<Int>) -> Bool {
        let after = edit.range.lowerBound + edit.text.utf16.count
        guard edit.changesText, edit.selection == after..<after, edit.openMarks == nil else { return false }
        return switch key {
        case .text(let text): edit.range == selection && edit.text == text
        case .return: edit.range == selection && edit.text == "\n"
        case .backspace where selection.isEmpty:
            edit.text.isEmpty && edit.range.upperBound == selection.lowerBound && string(edit.range).count == 1
        case .forwardDelete where selection.isEmpty:
            edit.text.isEmpty && edit.range.lowerBound == selection.lowerBound && string(edit.range).count == 1
        case .backspace, .forwardDelete, .clear: edit.text.isEmpty && edit.range == selection
        default: false
        }
    }

    @discardableResult
    mutating func apply(_ edit: TextEdit) -> Range<Int> { replace(edit.range, with: Array(edit.text.utf16)) }

    /// Two changes as one. `middle` is the text between them.
    func combined(_ first: TextEdit, _ second: TextEdit, after middle: MarkdownDocument) -> TextEdit {
        var last = middle
        last.apply(second)
        let growth = first.text.utf16.count - first.range.count
        let firstEnd = first.range.lowerBound + first.text.utf16.count
        let low = min(first.range.lowerBound, second.range.lowerBound)
        // The end in the text before both, and how far it is from the end of the text, which is the same after both.
        let high = max(first.range.upperBound, second.range.upperBound > firstEnd
            ? second.range.upperBound - growth : first.range.upperBound)
        var edit = second
        edit.range = low..<high
        edit.text = last.string(low..<(last.units.count - (units.count - high)))
        return edit
    }
}
