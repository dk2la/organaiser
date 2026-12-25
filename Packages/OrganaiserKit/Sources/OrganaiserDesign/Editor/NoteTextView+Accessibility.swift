#if canImport(AppKit)
import AppKit
import OrganaiserCore

/// VoiceOver reads the text without the marks and says the kind of every block, such as "Checkbox, done". The places it
/// asks about are in that text.
extension NoteTextView {
    private var spoken: SpokenText {
        if let spokenText { return spokenText }
        let new = SpokenText(page.document)
        spokenText = new
        return new
    }

    private func source(_ range: NSRange) -> NSRange { Range(range).map { NSRange(spoken.source($0)) } ?? range }

    private func spoken(_ range: NSRange) -> NSRange { Range(range).map { NSRange(spoken.spoken($0)) } ?? range }

    override func accessibilityValue() -> String? { spoken.string }

    override func accessibilityPlaceholderValue() -> String? { kind.placeholder }

    override func accessibilityNumberOfCharacters() -> Int { spoken.string.utf16.count }

    override func accessibilitySelectedTextRange() -> NSRange { spoken(selectedRange()) }

    override func setAccessibilitySelectedTextRange(_ range: NSRange) { setSelectedRange(source(range)) }

    override func accessibilitySelectedTextRanges() -> [NSValue]? {
        [NSValue(range: accessibilitySelectedTextRange())]
    }

    override func accessibilitySelectedText() -> String? {
        accessibilityString(for: accessibilitySelectedTextRange())
    }

    override func accessibilityString(for range: NSRange) -> String? {
        let text = spoken.string as NSString
        return NSMaxRange(range) <= text.length ? text.substring(with: range) : nil
    }

    override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? {
        accessibilityString(for: range).map { NSAttributedString(string: $0) }
    }

    override func accessibilityVisibleCharacterRange() -> NSRange {
        spoken(super.accessibilityVisibleCharacterRange())
    }

    override func accessibilityFrame(for range: NSRange) -> NSRect { super.accessibilityFrame(for: source(range)) }

    override func accessibilityRange(for point: NSPoint) -> NSRange { spoken(super.accessibilityRange(for: point)) }

    override func accessibilityLine(for index: Int) -> Int { super.accessibilityLine(for: spoken.source(index)) }

    override func accessibilityRange(forLine line: Int) -> NSRange { spoken(super.accessibilityRange(forLine: line)) }

    override func accessibilityRange(for index: Int) -> NSRange {
        let text = spoken.string as NSString
        guard index < text.length else { return NSRange(location: text.length, length: 0) }
        return text.rangeOfComposedCharacterSequence(at: index)
    }

    override func accessibilityStyleRange(for index: Int) -> NSRange {
        spoken(super.accessibilityStyleRange(for: spoken.source(index)))
    }

    /// Ticks the checkbox at the cursor.
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        let index = page.document.line(at: selectedRange().location)
        guard case .checkbox(let isDone) = page.document.lines[index].kind else { return nil }
        return [NSAccessibilityCustomAction(name: isDone ? "Mark as Not Done" : "Mark as Done") { [weak self] in
            self?.tick(index)
            return true
        }]
    }
}
#endif
