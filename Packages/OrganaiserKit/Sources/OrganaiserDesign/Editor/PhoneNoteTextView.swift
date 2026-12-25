#if canImport(UIKit)
import UIKit

/// The text of a Note on the iPhone. It still shows the Markdown; it is to use `MarkdownEditor` too (#125).
final class NoteTextView: UITextView, UITextViewDelegate {
    var actions: NoteTextEditor.Actions?
    var wantsCursor = false { didSet { if wantsCursor { placeCursorSoon() } } }
    private let styling = NoteTextStyling()

    init() {
        super.init(frame: .zero, textContainer: nil)
        delegate = self
        isScrollEnabled = false  // The page scrolls.
        backgroundColor = .clear
        textContainerInset = .zero
        textContainer.lineFragmentPadding = 0
        // They would change what Markdown means by the characters.
        smartQuotesType = .no
        smartDashesType = .no
        textStorage.delegate = styling
        typingAttributes = styling.title
        accessibilityLabel = "Note"
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: NoteTextView, _) in
            view.restyle()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Made in code only") }

    /// Shows a text that did not come from the keyboard; there is nothing of it to undo here.
    func show(_ new: String) {
        guard new != text else { return }
        let cursor = selectedRange
        text = new
        undoManager?.removeAllActions(withTarget: textStorage)
        selectedRange = NSRange(location: min(cursor.location, (new as NSString).length), length: 0)
    }

    /// The text size of the system changed.
    private func restyle() {
        textStorage.beginEditing()
        let everything = NSRange(location: 0, length: textStorage.length)
        textStorage.edited(.editedCharacters, range: everything, changeInLength: 0)
        textStorage.endEditing()
        typingAttributes = styling.typing(at: selectedRange.location, in: text)
        invalidateIntrinsicContentSize()
    }

    // MARK: Cursor

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if wantsCursor { placeCursorSoon() }
    }

    /// Not at once: this can come in the middle of an update of the screen.
    private func placeCursorSoon() {
        DispatchQueue.main.async { [weak self] in
            guard let self, wantsCursor, window != nil else { return }
            guard isFirstResponder || becomeFirstResponder() else { return }
            selectedRange = NSRange(location: (text as NSString).length, length: 0)
            actions?.cursorIsPlaced()
        }
    }

    override var keyCommands: [UIKeyCommand]? {
        [UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(leave))]
    }

    @objc private func leave() {
        resignFirstResponder()
        actions?.escape()
    }

    func textViewDidBeginEditing(_ textView: UITextView) { actions?.begin() }

    func textViewDidEndEditing(_ textView: UITextView) { actions?.end() }

    // MARK: Typing

    func textViewDidChange(_ textView: UITextView) {
        actions?.type(text)
        invalidateIntrinsicContentSize()
        keepCursorInSight()
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        guard selectedRange.length == 0, markedTextRange == nil else { return }
        typingAttributes = styling.typing(at: selectedRange.location, in: text)
    }

    /// The page around the text scrolls, and only the text knows where the cursor is.
    private func keepCursorInSight() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let end = selectedTextRange?.end else { return }
            var ancestor = superview
            while let view = ancestor, !(view is UIScrollView) { ancestor = view.superview }
            guard let page = ancestor as? UIScrollView else { return }
            let cursor = caretRect(for: end).insetBy(dx: 0, dy: -Spacing.xLarge)
            page.scrollRectToVisible(convert(cursor, to: page), animated: false)
        }
    }
}
#endif
