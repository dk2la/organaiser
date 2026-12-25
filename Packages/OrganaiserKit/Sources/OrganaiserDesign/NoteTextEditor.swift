import SwiftUI

/// The text of a Note, written in place: its first line is set as the title. It grows with the text and is meant for a
/// page that scrolls.
public struct NoteTextEditor: View {
    /// What the user does in the text.
    public struct Actions {
        let type: @MainActor (String) -> Void
        let begin: @MainActor () -> Void
        let end: @MainActor () -> Void
        let escape: @MainActor () -> Void
        let cursorIsPlaced: @MainActor () -> Void

        /// - Parameters:
        ///   - begin: the cursor is in the text.
        ///   - end: the cursor left the text, also with Escape.
        ///   - escape: Escape was pressed.
        ///   - cursorIsPlaced: what `wantsCursor` asked for is done.
        public init(
            type: @escaping @MainActor (String) -> Void, begin: @escaping @MainActor () -> Void,
            end: @escaping @MainActor () -> Void, escape: @escaping @MainActor () -> Void,
            cursorIsPlaced: @escaping @MainActor () -> Void
        ) {
            self.type = type
            self.begin = begin
            self.end = end
            self.escape = escape
            self.cursorIsPlaced = cursorIsPlaced
        }
    }

    private let text: String
    private let wantsCursor: Bool
    private let actions: Actions
    private let style = NoteStyle.for(.current)

    public init(text: String, wantsCursor: Bool, actions: Actions) {
        self.text = text
        self.wantsCursor = wantsCursor
        self.actions = actions
    }

    public var body: some View {
        NoteTextRepresentable(text: text, wantsCursor: wantsCursor, actions: actions)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text("Start writing")
                        .font(style.titleFont.font)
                        .foregroundStyle(ColorRole.textQuaternary.color)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }
}

#if canImport(AppKit)
private struct NoteTextRepresentable: NSViewRepresentable {
    let text: String
    let wantsCursor: Bool
    let actions: NoteTextEditor.Actions

    func makeNSView(context: Context) -> NoteTextView { NoteTextView.make() }

    func updateNSView(_ view: NoteTextView, context: Context) {
        view.actions = actions
        view.show(text)
        view.wantsCursor = wantsCursor
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NoteTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        return CGSize(width: width, height: nsView.height(for: width))
    }
}

final class NoteTextView: NSTextView, NSTextViewDelegate {
    var actions: NoteTextEditor.Actions?
    var wantsCursor = false { didSet { if wantsCursor { placeCursorSoon() } } }
    private let styling = NoteTextStyling()

    override init(frame: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frame, textContainer: container)
        setUp()
    }

    static func make() -> NoteTextView {
        // TextKit 1: the page needs the exact height of the whole text.
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        let view = NoteTextView(frame: .zero, textContainer: container)
        view.ownedStorage = storage
        return view
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Made in code only") }

    /// A text view does not keep a storage it was given.
    private var ownedStorage: NSTextStorage?
    /// Of its own: the one of the window would undo typing in a Note that is no longer open.
    private let undo = UndoManager()

    func undoManager(for view: NSTextView) -> UndoManager? { undo }

    private func setUp() {
        delegate = self
        isRichText = false
        importsGraphics = false
        allowsUndo = true
        drawsBackground = false
        textContainerInset = .zero
        textContainer?.lineFragmentPadding = 0
        textContainer?.widthTracksTextView = false  // See `height(for:)`.
        isVerticallyResizable = false
        // They would change what Markdown means by the characters.
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        textStorage?.delegate = styling
        typingAttributes = styling.title
        setAccessibilityLabel("Note")
    }

    /// Shows a text that did not come from the keyboard; there is nothing of it to undo here.
    func show(_ text: String) {
        guard text != string else { return }
        let cursor = selectedRange()
        string = text
        undo.removeAllActions()
        setSelectedRange(NSRange(location: min(cursor.location, (text as NSString).length), length: 0))
    }

    func height(for width: CGFloat) -> CGFloat {
        guard let textContainer, let layoutManager else { return NoteStyle.minimumTextHeight }
        // SwiftUI also asks about widths that the text does not get.
        isMeasuring = true
        setTextWidth(width)
        defer {
            isMeasuring = false
            if bounds.width > 0 { setTextWidth(bounds.width) }
        }
        layoutManager.ensureLayout(for: textContainer)
        return max(layoutManager.usedRect(for: textContainer).maxY.rounded(.up), NoteStyle.minimumTextHeight)
    }

    private var isMeasuring = false

    private func setTextWidth(_ width: CGFloat) {
        guard let textContainer, textContainer.size.width != width else { return }
        textContainer.size = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        // A new width of the text makes the view set its frame again.
        if !isMeasuring { setTextWidth(size.width) }
    }

    // MARK: Cursor

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if wantsCursor { placeCursorSoon() }
    }

    /// Not at once: this can come in the middle of an update of the screen.
    private func placeCursorSoon() {
        DispatchQueue.main.async { [weak self] in
            guard let self, wantsCursor, let window else { return }
            guard window.firstResponder === self || window.makeFirstResponder(self) else { return }
            setSelectedRange(NSRange(location: (string as NSString).length, length: 0))
            actions?.cursorIsPlaced()
        }
    }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        actions?.begin()
        return true
    }

    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        actions?.end()
        return true
    }

    override func cancelOperation(_ sender: Any?) {
        window?.makeFirstResponder(nil)
        actions?.escape()
    }

    // MARK: Typing

    func textDidChange(_ notification: Notification) {
        actions?.type(string)
        invalidateIntrinsicContentSize()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        guard selectedRange().length == 0, !hasMarkedText() else { return }
        typingAttributes = styling.typing(at: selectedRange().location, in: string)
    }
}
#else
private struct NoteTextRepresentable: UIViewRepresentable {
    let text: String
    let wantsCursor: Bool
    let actions: NoteTextEditor.Actions

    func makeUIView(context: Context) -> NoteTextView { NoteTextView() }

    func updateUIView(_ view: NoteTextView, context: Context) {
        view.actions = actions
        view.show(text)
        view.wantsCursor = wantsCursor
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: NoteTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        let fitting = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: max(fitting.height.rounded(.up), NoteStyle.minimumTextHeight))
    }
}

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
