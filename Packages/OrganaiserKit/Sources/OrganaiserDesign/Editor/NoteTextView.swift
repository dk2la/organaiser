#if canImport(AppKit)
import AppKit
import OrganaiserCore

/// The editor on the Mac. The text in it is the Markdown that is stored; `EditorLayoutManager` leaves out the marks and
/// `EditorDrawing` puts bullets and checkboxes in their place. What a key does comes from `MarkdownEditor`. So a part
/// of the text that nobody edits cannot change, and undo, input methods and dictation work on the real text.
final class NoteTextView: NSTextView, NSTextViewDelegate, EditorTextView {
    var actions: NoteTextEditor.Actions?
    var wantsCursor = false { didSet { if wantsCursor { placeCursorSoon() } } }

    let kind: EditorKind
    let page: EditorPage
    let layout: EditorLayoutManager
    let styling: EditorStyling
    /// Of its own: the one of the window would undo typing in a Note that is no longer open.
    let undo = UndoManager()
    /// A text view does not keep a storage it was given.
    private let ownedStorage: NSTextStorage

    var knownChanges = 0
    /// While a movement of the cursor goes on step by step.
    var isMoving = false
    var isAskingForLink = false
    var reportedTexts = ReportedTexts()
    lazy var panel = EditorPanel(view: self)
    var spokenText: SpokenText?
    private var isMeasuring = false

    static func make(_ kind: EditorKind = .note) -> NoteTextView {
        // TextKit 1: the page needs the exact height of the whole text.
        let page = EditorPage(hasTitle: kind.hasTitle, measures: .mac)
        let (storage, layout) = (NSTextStorage(), EditorLayoutManager(page: page))
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        return NoteTextView(kind: kind, page: page, storage: storage, layout: layout, container: container)
    }

    private init(
        kind: EditorKind, page: EditorPage, storage: NSTextStorage, layout: EditorLayoutManager,
        container: NSTextContainer
    ) {
        (self.kind, self.page, self.layout, ownedStorage) = (kind, page, layout, storage)
        styling = EditorStyling(page: page)
        super.init(frame: .zero, textContainer: container)
        setUp()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Made in code only") }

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
        allowedWritingToolsResultOptions = .plainText
        linkTextAttributes = [
            .foregroundColor: EditorStyling.color(.accent), .cursor: NSCursor.pointingHand
        ]
        insertionPointColor = EditorStyling.color(.text)
        textStorage?.delegate = styling
        typingAttributes = styling.attributes(ofLine: 0)
        setAccessibilityLabel(kind.name)
    }

    /// Shows a text that did not come from the keyboard; there is nothing of it to undo here.
    func show(_ text: String) {
        // A description is saved, without the space around it, when the field for a link takes the keyboard.
        if isAskingForLink, text == string.trimmingCharacters(in: .whitespacesAndNewlines) { return }
        guard reportedTexts.isFromElsewhere(text), text != string else { return }
        let cursor = selectedRange()
        page.editor.show(text)
        styling.isShowingNewText = true
        string = text
        styling.isShowingNewText = false
        undo.removeAllActions()
        textChanged()
        setSelectedRange(NSRange(location: min(cursor.location, (text as NSString).length), length: 0))
    }

    // MARK: Size

    func height(for width: CGFloat) -> CGFloat {
        guard let textContainer else { return 0 }
        // SwiftUI also asks about widths that the text does not get.
        isMeasuring = true
        setTextWidth(width)
        defer {
            isMeasuring = false
            if bounds.width > 0 { setTextWidth(bounds.width) }
        }
        layout.ensureLayout(for: textContainer)
        return layout.usedRect(for: textContainer).maxY.rounded(.up)
    }

    private func setTextWidth(_ width: CGFloat) {
        guard let textContainer, textContainer.size.width != width else { return }
        textContainer.size = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        // A new width of the text makes the view set its frame again.
        if !isMeasuring { setTextWidth(size.width) }
    }

    // MARK: Focus

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { panel.close() }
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
        if !isAskingForLink { actions?.begin() }
        redraw()
        return true
    }

    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        redraw()
        guard !isAskingForLink else { return true }
        page.editor.closeMenu()
        updateMenu()
        actions?.end()
        return true
    }

    /// Escape: closes the menu of blocks first.
    override func cancelOperation(_ sender: Any?) {
        guard page.editor.menu == nil else {
            page.editor.closeMenu()
            return updateMenu()
        }
        window?.makeFirstResponder(nil)
        actions?.escape()
    }

    /// The system makes the cursor as high as the row with the space around it. Here it is as high as the letters.
    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        guard subview is NSTextInsertionIndicator else { return }
        subview.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(fitCursor), name: NSView.frameDidChangeNotification, object: subview)
    }

    @objc private func fitCursor(_ notification: Notification) {
        guard let cursor = notification.object as? NSView, NSMaxRange(selectedRange()) <= page.document.units.count,
              cursor.frame.height > 0 else { return }
        let row = cursor.frame
        let (top, height) = layout.cursor(inRow: row, ofLine: page.document.line(at: selectedRange().location))
        guard row.height != height else { return }
        cursor.frame = NSRect(x: row.minX, y: top, width: row.width, height: height)
    }

    // MARK: Drawing

    /// What is on the screen or next to it: the view is as high as the whole text.
    func redraw() { setNeedsDisplay(visibleRect.union(preparedContentRect)) }

    var drawing: EditorDrawing {
        EditorDrawing(page: page, layout: layout, width: bounds.width)
    }

    override func drawBackground(in dirty: NSRect) {
        super.drawBackground(in: dirty)
        lines(in: dirty).map(drawing.drawBackground)
        drawPlaceholder()
    }

    override func draw(_ dirty: NSRect) {
        super.draw(dirty)
        lines(in: dirty).map(drawing.drawMarks)
    }

    private func lines(in rect: NSRect) -> ClosedRange<Int>? {
        guard let textContainer else { return nil }
        layout.ensureLayout(for: textContainer)
        return layout.lines(of: layout.glyphRange(forBoundingRect: rect, in: textContainer))
    }

    private func drawPlaceholder() {
        let hasCursor = window?.firstResponder === self && !hasMarkedText()
        for prompt in prompts(hasCursor: hasCursor) {
            drawing.draw(
                prompt.text, x: page.line(prompt.line).indent, of: prompt.line, color: .textTertiary)
        }
    }
}
#endif
