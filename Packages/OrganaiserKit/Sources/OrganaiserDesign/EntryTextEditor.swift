#if os(macOS)
import AppKit
import SwiftUI

/// The text of quick entry (`.pop textarea`). Return saves it and Shift-Return begins a new line. It has the keyboard
/// as long as it is there, and grows with the text up to a limit, where it scrolls.
public struct EntryTextEditor: NSViewRepresentable {
    /// What the keys do that are not for the text.
    public struct Actions {
        let save: @MainActor () -> Void
        let find: @MainActor () -> Void
        let leave: @MainActor () -> Void

        /// - Parameters:
        ///   - save: Return.
        ///   - find: Command-Return.
        ///   - leave: Escape.
        public init(
            save: @escaping @MainActor () -> Void, find: @escaping @MainActor () -> Void,
            leave: @escaping @MainActor () -> Void
        ) {
            self.save = save
            self.find = find
            self.leave = leave
        }
    }

    @Binding private var text: String
    private let prompt: String
    private let isEditable: Bool
    private let mostHeight: CGFloat
    private let actions: Actions

    /// - Parameter isEditable: false while the user speaks and the words come in by themselves.
    public init(
        text: Binding<String>, prompt: String, isEditable: Bool = true, mostHeight: CGFloat = 320, actions: Actions
    ) {
        _text = text
        self.prompt = prompt
        self.isEditable = isEditable
        self.mostHeight = mostHeight
        self.actions = actions
    }

    /// `min-height`
    private static let leastHeight: CGFloat = 92

    public func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = EntryTextView.make()
        return scroll
    }

    public func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? EntryTextView else { return }
        view.actions = actions
        view.prompt = prompt
        view.type = { text = $0 }
        view.isEditable = isEditable
        view.show(text)
    }

    public func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0,
              let view = nsView.documentView as? EntryTextView else { return nil }
        return CGSize(width: width, height: min(max(view.height(for: width), Self.leastHeight), mostHeight))
    }
}

final class EntryTextView: NSTextView, NSTextViewDelegate {
    var actions: EntryTextEditor.Actions?
    var type: (@MainActor (String) -> Void)?
    var prompt = "" {
        didSet {
            setAccessibilityLabel(prompt)
            needsDisplay = true
        }
    }

    /// The text is as large as a browser draws a text field that names no size of its own: 13⅓ points.
    private static let textFont = MacType.font(size: 40 / 3, weight: nil, design: .default)

    static func make() -> EntryTextView {
        let view = EntryTextView(usingTextLayoutManager: false)
        view.setUp()
        return view
    }

    private func setUp() {
        delegate = self
        isRichText = false
        importsGraphics = false
        allowsUndo = true
        drawsBackground = false
        font = Self.textFont
        textColor = NSColor(ColorRole.text.color)
        insertionPointColor = NSColor(ColorRole.text.color)
        textContainerInset = NSSize(width: 18, height: 16)
        textContainer?.lineFragmentPadding = 0
        textContainer?.widthTracksTextView = true
        isVerticallyResizable = true
        autoresizingMask = .width
        // The text may become Markdown.
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
    }

    /// Shows a text that did not come from the keyboard, such as what the user says.
    func show(_ text: String) {
        guard text != string else { return }
        string = text
        setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        scrollRangeToVisible(selectedRange())
        needsDisplay = true
    }

    func height(for width: CGFloat) -> CGFloat {
        let size = NSSize(width: width - 2 * textContainerInset.width, height: .greatestFiniteMagnitude)
        // An empty last line counts too, which the size of the string leaves out.
        let shown = string.isEmpty || string.hasSuffix("\n") ? string + " " : string
        let text = NSAttributedString(string: shown, attributes: [.font: font ?? Self.textFont])
        let height = text.boundingRect(with: size, options: [.usesLineFragmentOrigin, .usesFontLeading]).height
        return height.rounded(.up) + 2 * textContainerInset.height
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Not at once: this can come in the middle of an update of the screen.
        DispatchQueue.main.async { [weak self] in
            guard let self, let window else { return }
            window.makeFirstResponder(self)
        }
    }

    func textDidChange(_ notification: Notification) {
        type?(string)
        needsDisplay = true
    }

    // MARK: Keys

    override func keyDown(with event: NSEvent) {
        if !takes(event) { super.keyDown(with: event) }
    }

    /// Keys with Command come here first, before the menu bar.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        window?.firstResponder === self && takes(event) || super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) { actions?.leave() }

    private func takes(_ event: NSEvent) -> Bool {
        // Return ends a word that an input method is composing.
        guard Self.returnKeys.contains(event.keyCode), !hasMarkedText() else { return false }
        switch event.modifierFlags.intersection([.command, .shift, .option, .control]) {
        case []: actions?.save()
        case .command: actions?.find()
        default: return false
        }
        return true
    }

    /// That of the letters and that of the numbers.
    private static let returnKeys: Set<UInt16> = [36, 76]

    // MARK: Prompt

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty else { return }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: Self.textFont, .foregroundColor: NSColor(PanelColor.prompt)
        ]
        prompt.draw(
            with: bounds.insetBy(dx: textContainerInset.width, dy: textContainerInset.height),
            options: .usesLineFragmentOrigin, attributes: attributes)
    }
}
#endif
