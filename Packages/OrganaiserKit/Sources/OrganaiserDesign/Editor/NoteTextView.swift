#if canImport(AppKit)
import AppKit
import OrganaiserCore

/// What differs between the text of a Note and a description.
struct EditorKind: Hashable, Sendable {
    var hasTitle: Bool
    /// In the first line while there is no text.
    var placeholder: String
    /// What VoiceOver calls the text.
    var name: String
    var minimumHeight: CGFloat

    static let note = EditorKind(
        hasTitle: true, placeholder: "Start writing", name: "Note", minimumHeight: NoteStyle.minimumTextHeight)
    static let description = EditorKind(
        hasTitle: false, placeholder: "Add description…", name: "Description", minimumHeight: 0)
}

/// The editor on the Mac. The text in it is the Markdown that is stored; `EditorLayoutManager` leaves out the marks and
/// `EditorDrawing` puts bullets and checkboxes in their place. What a key does comes from `MarkdownEditor`. So a part
/// of the text that nobody edits cannot change, and undo, input methods and dictation work on the real text.
final class NoteTextView: NSTextView, NSTextViewDelegate {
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

    /// More than 0 while a change is made that the editor knows about.
    var knownChanges = 0
    /// While a movement of the cursor goes on step by step.
    var isMoving = false
    /// While the field for the address of a link has the keyboard: the text is not left then.
    var isAskingForLink = false
    lazy var panel = EditorPanel(view: self)
    /// For VoiceOver, until the text changes.
    var spokenText: SpokenText?
    private var isMeasuring = false

    static func make(_ kind: EditorKind = .note) -> NoteTextView {
        // TextKit 1: the page needs the exact height of the whole text.
        let page = EditorPage(hasTitle: kind.hasTitle)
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
        guard text != string else { return }
        // A description is saved, without the space around it, when the field for a link takes the keyboard.
        if isAskingForLink, text == string.trimmingCharacters(in: .whitespacesAndNewlines) { return }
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
        guard let textContainer else { return kind.minimumHeight }
        // SwiftUI also asks about widths that the text does not get.
        isMeasuring = true
        setTextWidth(width)
        defer {
            isMeasuring = false
            if bounds.width > 0 { setTextWidth(bounds.width) }
        }
        layout.ensureLayout(for: textContainer)
        return max(layout.usedRect(for: textContainer).maxY.rounded(.up), kind.minimumHeight)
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
        let index = page.document.line(at: selectedRange().location)
        let line = EditorLine(index, in: page.document)
        let (row, font) = (cursor.frame, line.style.font)
        let isFirstRow = row.minY < layout.rect(ofLine: index).minY + 1
        guard row.height != font.ascent + font.descent else { return }
        let baseline = EditorLayoutManager.onPixel(row.minY + (isFirstRow ? line.top : 0) + line.baseline)
        cursor.frame = NSRect(
            x: row.minX, y: baseline - font.ascent, width: row.width, height: font.ascent + font.descent)
    }

    // MARK: Drawing

    /// What is on the screen or next to it: the view is as high as the whole text.
    func redraw() { setNeedsDisplay(visibleRect.union(preparedContentRect)) }

    var drawing: EditorDrawing {
        EditorDrawing(document: page.document, layout: layout, width: bounds.width)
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
        let glyphs = layout.glyphRange(forBoundingRect: rect, in: textContainer)
        let characters = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        return page.document.line(at: characters.location)...page.document.line(at: NSMaxRange(characters))
    }

    /// `.b.ph::after`: in the first line while it is empty, and in an empty one with the cursor.
    private func drawPlaceholder() {
        let document = page.document
        func isEmpty(_ index: Int) -> Bool { !document.showsAnything(in: document.lines[index].range) }
        func draw(_ text: String, _ index: Int) {
            drawing.draw(text, x: EditorLine(index, in: document).indent, of: index, color: .textTertiary)
        }
        if isEmpty(0), kind.hasTitle || string.isEmpty { draw(kind.placeholder, 0) }
        guard window?.firstResponder === self, selectedRange().length == 0, !hasMarkedText() else { return }
        let index = document.line(at: selectedRange().location)
        let isFirst = index == 0 && (kind.hasTitle || string.isEmpty)
        if !isFirst, isEmpty(index), document.lines[index].kind != .rule { draw("Write, or / for blocks", index) }
    }
}
#endif
