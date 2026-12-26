#if canImport(AppKit)
import AppKit
import OrganaiserCore

/// What VoiceOver asks a text of the Mac about; see `EditorTextView.spoken`.
extension NoteTextView {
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
        guard let (name, index) = spokenTick else { return nil }
        return [NSAccessibilityCustomAction(name: name) { [weak self] in
            self?.tick(index)
            return true
        }]
    }
}
#endif
