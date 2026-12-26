/// The editor of Notes and descriptions without its view: a text, a cursor and a key go in, and what to change comes
/// out. The same on the Mac and the iPhone.
///
/// The text view makes every change, also those it knows by itself (`TextEdit.isPlain`), and tells it here with
/// `replace`; so undo, input methods and dictation are those of the system. After a change that came from
/// `edit(for:)` it calls `finish`.
public struct MarkdownEditor: Hashable, Sendable {
    public private(set) var document: MarkdownDocument
    public private(set) var selection = 0..<0
    /// The menu of blocks, while it is open and has something to offer.
    public var menu: BlockMenu? { openMenu.flatMap { $0.hits.isEmpty ? nil : $0 } }

    private var openMenu: BlockMenu?
    /// Where the menu was closed with Escape: it stays closed until the `/` is gone.
    private var closedMenu: Int?
    /// See `TextEdit.openMarks`.
    private var openMarks: Range<Int>?
    /// What the next word becomes, after `⌘B` without a selection.
    private var formats: [InlineSpan.Kind] = []

    public init(_ text: String = "", hasTitle: Bool) {
        document = MarkdownDocument(text, hasTitle: hasTitle)
    }

    // MARK: Changes the text view made

    /// Another text is shown.
    public mutating func show(_ text: String) {
        self = MarkdownEditor(text, hasTitle: document.hasTitle)
    }

    /// Returns the lines that look different now.
    @discardableResult
    public mutating func replace(_ range: Range<Int>, with text: some Collection<UInt16>) -> Range<Int> {
        openMarks = nil
        return document.replace(range, with: text)
    }

    /// The cursor moved.
    public mutating func select(_ range: Range<Int>) {
        guard range != selection else { return }
        let isSameLine = document.line(at: range.lowerBound) == document.line(at: selection.lowerBound)
        selection = range
        (openMarks, formats) = (nil, [])
        // One that was opened without a `/` closes with every movement.
        if !isSameLine || document.menuQuery(at: range.lowerBound) == nil { openMenu = nil }
    }

    /// The user typed, or `edit` was made: opens, filters or closes the menu.
    public mutating func finish(_ edit: TextEdit? = nil) {
        if let edit { openMarks = edit.openMarks }
        guard selection.isEmpty, let query = document.menuQuery(at: selection.lowerBound) else {
            (openMenu, closedMenu) = (nil, nil)
            return
        }
        guard closedMenu != document.lines[document.line(at: selection.lowerBound)].start else { return }
        openMenu = BlockMenu(query: query, index: openMenu?.index ?? 0)
    }

    // MARK: Keys

    public mutating func edit(for key: EditorKey) -> TextEdit? {
        if menu != nil, key == .return { return choose() }
        guard selection.isEmpty else { return document.edit(for: key, at: selection) }
        switch key {
        case .text(let text):
            if let openMarks, let edit = document.reopening(openMarks, with: text, at: selection.lowerBound) {
                return edit
            }
            if !formats.isEmpty, let edit = formatted(text) { return edit }
        case .bold, .italic:
            let kind = key == .bold ? InlineSpan.Kind.bold : .italic
            if let edit = document.edit(for: key, at: selection) { return edit }
            if formats.contains(kind) { formats.removeAll { $0 == kind } } else { formats.append(kind) }
            return nil
        default: break
        }
        return document.edit(for: key, at: selection)
    }

    /// Replaces a part of the text that is not the selection, as the system does to correct a word.
    public func edit(replacing range: Range<Int>, with text: String) -> TextEdit? {
        document.edit(for: text.isEmpty ? .clear : .text(text), at: range)
    }

    private func formatted(_ text: String) -> TextEdit? {
        let kind = document.lines[document.line(at: selection.lowerBound)].kind
        guard ![.title, .code, .fence(opens: true)].contains(kind), !text.contains(where: \.isWhitespace) else {
            return nil
        }
        let marks = formats.map { $0 == .bold ? "**" : "*" }.joined()
        return TextEdit(
            selection, marks + text + String(marks.reversed()),
            cursor: selection.lowerBound + marks.utf16.count + text.utf16.count)
    }

    // MARK: The menu

    public mutating func moveInMenu(by step: Int) { openMenu?.move(by: step) }

    /// Escape: the `/` stays as text.
    public mutating func closeMenu() {
        openMenu = nil
        closedMenu = document.lines[document.line(at: selection.lowerBound)].start
    }

    /// Opens the menu with all blocks for the lines of the selection, without a `/`. The block they are is
    /// highlighted.
    public mutating func openBlocks() {
        guard let current = state.block else { return }
        openMenu = BlockMenu(query: "", index: BlockMenu.entries.firstIndex(of: current) ?? 0)
    }

    /// Makes the block what is highlighted, or the entry that was clicked.
    public func choose(_ entry: BlockMenu.Entry? = nil) -> TextEdit? {
        guard let entry = entry ?? menu.map({ $0.hits[$0.index] }) else { return nil }
        if selection.isEmpty, document.menuQuery(at: selection.lowerBound) != nil {
            return document.turning(at: selection.lowerBound, into: entry)
        }
        // What the block is already it stays.
        let unchanged = TextEdit(selection.lowerBound..<selection.lowerBound, "", selection: selection)
        guard state.block != entry else { return unchanged }
        return document.edit(for: .block(entry), at: selection) ?? unchanged
    }

    // MARK: What the buttons show

    /// What the text at the cursor is, for the buttons that change it.
    public struct State: Hashable, Sendable {
        /// nil where there are no blocks to choose from: in the title of a Note and at a separator.
        public var block: BlockMenu.Entry?
        /// Whether what is selected, or typed next, is bold.
        public var isBold = false
        public var isItalic = false
        public var isLink = false
        /// Whether there can be formatted text here.
        public var canFormat = false

        public init() {}
    }

    public var state: State {
        var state = State()
        state.block = document.block(at: selection.lowerBound)
        guard let block = state.block, block.start != nil else { return state }
        state.canFormat = true
        state.isBold = formats.contains(.bold) || document.isFormatted(selection, as: .bold)
        state.isItalic = formats.contains(.italic) || document.isFormatted(selection, as: .italic)
        state.isLink = document.link(at: selection) != nil
        return state
    }
}
