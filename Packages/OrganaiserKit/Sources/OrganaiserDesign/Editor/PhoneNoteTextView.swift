#if canImport(UIKit)
import OrganaiserCore
import UIKit

/// The editor on the iPhone. As on the Mac the text in it is the Markdown that is stored, laid out by
/// `EditorLayoutManager` without its marks, and what a key does comes from `MarkdownEditor`. The page around it
/// scrolls; the view is as high as the text.
final class NoteTextView: UITextView, UITextViewDelegate, EditorTextView {
    var actions: NoteTextEditor.Actions?
    var wantsCursor = false { didSet { if wantsCursor { placeCursorSoon() } } }

    let kind: EditorKind
    let page: EditorPage
    let layout: EditorLayoutManager
    let styling: EditorStyling
    let history = EditorHistory()
    /// A text view does not keep a storage it was given.
    private let ownedStorage: NSTextStorage

    var knownChanges = 0
    var isAskingForLink = false
    var reportedTexts = ReportedTexts()
    lazy var panel = EditorPanel(view: self)
    lazy var bar = EditorBar(view: self)
    var spokenText: SpokenText?
    /// The blocks of the text for VoiceOver, until the text or its layout changes.
    var spokenBlocks: [EditorBlockElement]?

    private var isMeasuring = false
    /// Whether the text is changing, which moves the cursor too.
    var isTextNew = false
    /// When a finger was last on the text.
    var lastTouch: TimeInterval = 0
    /// When the page last had to scroll to the cursor.
    var cursorShownAt: TimeInterval = 0
    private var lastHeight: CGFloat = 0
    private let prompts = [UILabel(), UILabel()]
    lazy var touches = EditorTouches(view: self)

    static func make(_ kind: EditorKind = .note) -> NoteTextView {
        // TextKit 1, as on the Mac.
        let page = EditorPage(hasTitle: kind.hasTitle, measures: EditorMeasures(.current))
        let (storage, layout) = (NSTextStorage(), EditorLayoutManager(page: page))
        let container = EndlessTextContainer()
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

    private func setUp() {
        delegate = self
        isScrollEnabled = false
        backgroundColor = .clear
        tintColor = EditorStyling.color(.accent)  // Of the cursor and the selection, also in a sheet.
        textContainerInset = .zero
        textContainer.lineFragmentPadding = 0
        textContainer.widthTracksTextView = false  // See `height(for:)`.
        textContainer.heightTracksTextView = false
        clipsToBounds = false  // A checkbox takes a finger that is a bit left of the text.
        // They would change what Markdown means by the characters.
        smartQuotesType = .no
        smartDashesType = .no
        smartInsertDeleteType = .no
        // It would put a guess into the text that is saved.
        inlinePredictionType = .no
        allowedWritingToolsResultOptions = .plainText
        textDragInteraction?.isEnabled = false  // It would take marks apart.
        textStorage.delegate = styling
        styling.willReplace = { [weak self] start, old, new in
            guard let self else { return }
            isTextNew = true
            history.record(EditorHistory.Change(start: start, old: old, new: new), selection: page.editor.selection)
        }
        history.apply = { [weak self] in self?.apply($0, selecting: $1) }
        typingAttributes = styling.attributes(ofLine: 0)
        accessibilityLabel = kind.name
        for prompt in prompts {
            prompt.isAccessibilityElement = false
            prompt.isHidden = true
            addSubview(prompt)
        }
        touches.install()
        registerForTraitChanges(
            [UITraitPreferredContentSizeCategory.self, UITraitDisplayScale.self]
        ) { (view: NoteTextView, _) in view.measureAgain() }
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: NoteTextView, _) in view.redraw() }
    }

    /// Shows a text that did not come from the keyboard; there is nothing of it to undo here.
    func show(_ new: String) {
        // A description is saved, without the space around it, when the field for a link takes the keyboard.
        if isAskingForLink, new == text.trimmingCharacters(in: .whitespacesAndNewlines) { return }
        guard reportedTexts.isFromElsewhere(new), new != text else { return }
        let cursor = selectedRange
        knownChanges += 1
        page.editor.show(new)
        styling.isShowingNewText = true
        text = new
        styling.isShowingNewText = false
        history.forget()
        selectedRange = NSRange(location: min(cursor.location, (new as NSString).length), length: 0)
        knownChanges -= 1
        page.editor.select(selectedPlaces)
        textChanged()
        updateMenu()
    }

    // MARK: Size

    /// The text size of the system changed, or the view came to a screen.
    private func measureAgain() {
        let measures = EditorMeasures(traitCollection)
        guard measures != page.measures else { return }
        page.measures = measures
        styling.styleAgain(textStorage)
        layout.invalidateLayout(
            forCharacterRange: NSRange(location: 0, length: textStorage.length), actualCharacterRange: nil)
        styleTyping()
        textChanged()
    }

    func height(for width: CGFloat) -> CGFloat {
        measureAgain()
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
        guard textContainer.size.width != width else { return }
        textContainer.size.width = width
    }

    override func layoutSubviews() {
        if !isMeasuring { setTextWidth(bounds.width) }
        super.layoutSubviews()
        placePrompts()
        spokenBlocks = nil
        if bounds.height != lastHeight {
            lastHeight = bounds.height
            heightChanged()
        }
    }

    // MARK: Focus

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { panel.close() } else { measureAgain() }
        if wantsCursor { placeCursorSoon() }
    }

    /// Not at once: this can come in the middle of an update of the screen.
    private func placeCursorSoon() {
        DispatchQueue.main.async { [weak self] in
            guard let self, wantsCursor, window != nil else { return }
            guard isFirstResponder || becomeFirstResponder() else { return }
            selectedRange = NSRange(location: textStorage.length, length: 0)
            actions?.cursorIsPlaced()
            showCursor()
        }
    }

    override var inputAccessoryView: UIView? {
        get { bar.view }
        set {}
    }

    override var undoManager: UndoManager? { history.manager }

    func textViewDidBeginEditing(_ textView: UITextView) {
        if !isAskingForLink { actions?.begin() }
        focusChanged()
        showCursor()
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        focusChanged()
        guard !isAskingForLink else { return }
        page.editor.closeMenu()
        updateMenu()
        actions?.end()
    }

    private func focusChanged() {
        placeChanged()
        placePrompts()
        spokenBlocks = nil
        UIAccessibility.post(notification: .layoutChanged, argument: isFirstResponder ? self : nil)
    }

    /// Escape: closes the menu of blocks first.
    @objc func leave() {
        guard page.editor.menu == nil else {
            page.editor.closeMenu()
            return updateMenu()
        }
        resignFirstResponder()
        actions?.escape()
    }

    // MARK: Drawing

    var drawing: EditorDrawing { EditorDrawing(page: page, layout: layout, width: textContainer.size.width) }

    /// Also what stands for marks, which can change with a line far above, such as the number of an item.
    func redraw() {
        layout.invalidateDisplay(forCharacterRange: NSRange(location: 0, length: textStorage.length))
    }

    func placePrompts() {
        let shown = prompts(hasCursor: isFirstResponder && markedTextRange == nil)
        for (index, label) in prompts.enumerated() {
            label.isHidden = index >= shown.count
            guard index < shown.count else { continue }
            let line = page.line(shown[index].line)
            label.attributedText = NSAttributedString(string: shown[index].text, attributes: [
                .font: line.style.font.platformFont, .foregroundColor: EditorStyling.color(.textTertiary),
                .tracking: line.style.tracking
            ])
            let top = layout.rect(ofLine: shown[index].line).minY + line.top
            label.frame = CGRect(
                x: line.indent, y: top, width: max(0, textContainer.size.width - line.indent),
                height: line.style.lineHeight)
        }
    }
}

/// The text view makes its container as high as itself. The next line would then have no place in it, and the view
/// would not learn that it has to grow.
private final class EndlessTextContainer: NSTextContainer {
    init() { super.init(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude)) }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("Made in code only") }

    override var size: CGSize {
        get { super.size }
        set { super.size = CGSize(width: newValue.width, height: .greatestFiniteMagnitude) }
    }
}
#endif
