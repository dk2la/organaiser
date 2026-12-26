import OrganaiserCore
import SwiftUI

/// What differs between the text of a Note and a description.
struct EditorKind: Hashable, Sendable {
    var hasTitle: Bool
    /// In the first line while there is no text.
    var placeholder: String
    /// What VoiceOver calls the text.
    var name: String

    static let note = EditorKind(hasTitle: true, placeholder: "Start writing", name: "Note")
    static let description = EditorKind(hasTitle: false, placeholder: "Add description…", name: "Description")
}

/// What the text views of the Mac and the iPhone have in common: the text in them is the Markdown that is stored, and
/// what a key does to it comes from `MarkdownEditor`. The members are what each system does in its own way.
@MainActor
protocol EditorTextView: AnyObject {
    var actions: NoteTextEditor.Actions? { get }
    var kind: EditorKind { get }
    var page: EditorPage { get }
    var layout: EditorLayoutManager { get }
    var panel: EditorPanel { get }

    /// More than 0 while a change is made that the editor knows about.
    var knownChanges: Int { get set }
    /// While the field for the address of a link has the keyboard: the text is not left then.
    var isAskingForLink: Bool { get set }
    var reportedTexts: ReportedTexts { get set }
    /// For VoiceOver, until the text changes.
    var spokenText: SpokenText? { get set }

    /// Whether the keyboard types into the text.
    var isWriting: Bool { get }
    var selectedPlaces: Range<Int> { get }

    /// Selects without looking for a place that can be seen.
    func selectAsItIs(_ range: NSRange)
    /// Changes the text and the selection, as one step to undo.
    func carryOut(_ edit: TextEdit)
    func takeKeyboard()
    /// Scrolls to the cursor.
    func showCursor()
    /// The cursor or the text at it is another one: for buttons that show what is there.
    func placeChanged()
    func open(_ address: URL)
}

// MARK: Changes

extension EditorTextView {
    /// Tells whoever shows the text what is in it now.
    func report(_ text: String) {
        reportedTexts.report(text)
        actions?.type(text)
    }

    /// Does what the editor says about a key.
    /// - Parameter native: what the text view does for it by itself. It is used where the result is the same, because
    ///   then a word that was typed is undone at once.
    /// - Returns: whether the key did something.
    @discardableResult
    func press(_ key: EditorKey, native: (() -> Void)? = nil) -> Bool {
        page.editor.select(selectedPlaces)
        guard let edit = page.editor.edit(for: key) else {
            placeChanged()
            return false
        }
        make(edit, native: edit.isPlain ? native : nil)
        return true
    }

    func make(_ edit: TextEdit, native: (() -> Void)? = nil) {
        if let native {
            knownChanges += 1
            native()
            knownChanges -= 1
            selectAsItIs(NSRange(edit.selection))
        } else {
            carryOut(edit)
        }
        page.editor.select(edit.selection)
        page.editor.finish(edit)
        updateMenu()
        showCursor()
    }

    /// Ticks a checkbox without putting the cursor there, and saves that when nobody is writing.
    func tick(_ index: Int) {
        guard let edit = page.document.ticking(line: index, keeping: selectedPlaces) else { return }
        make(edit)
        if !isWriting { actions?.end() }
    }

    /// What empty lines say: the first one while there is no text, and the one with the cursor (`.b.ph::after`).
    func prompts(hasCursor: Bool) -> [(line: Int, text: String)] {
        let document = page.document
        func isEmpty(_ index: Int) -> Bool { !document.showsAnything(in: document.lines[index].range) }
        let isFirstPrompted = kind.hasTitle || document.units.isEmpty
        var result: [(line: Int, text: String)] = []
        if isEmpty(0), isFirstPrompted { result.append((0, kind.placeholder)) }
        guard hasCursor, selectedPlaces.isEmpty else { return result }
        let index = document.line(at: selectedPlaces.lowerBound)
        if index > 0 || !isFirstPrompted, isEmpty(index), document.lines[index].kind != .rule {
            result.append((index, "Write, or / for blocks"))
        }
        return result
    }
}

// MARK: The menu of blocks and links

extension EditorTextView {
    func updateMenu() {
        placeChanged()
        guard !isAskingForLink else { return }
        guard let menu = page.editor.menu, isWriting else { return panel.close() }
        let content = BlockMenuView(menu: menu) { [weak self] entry in
            guard let self, let edit = page.editor.choose(entry) else { return }
            make(edit)
        }
        let line = page.document.line(at: selectedPlaces.lowerBound)
        if !panel.show(content, size: content.size, line: line) { page.editor.closeMenu() }
    }

    /// Makes the selected text a link, or changes the one at the cursor.
    func askForLink() {
        let range = selectedPlaces
        guard !isAskingForLink else { return }
        let index = page.document.line(at: range.lowerBound)
        guard ![.title, .code, .fence(opens: true)].contains(page.document.lines[index].kind) else { return }
        page.editor.closeMenu()
        updateMenu()
        let old = page.document.link(at: range)?.address
        let field = LinkField(
            address: old,
            open: { [weak self] in old.flatMap(URL.init(string:)).map { self?.openLink($0) } },
            finish: { [weak self] in self?.finishLink($0) },
            leave: { [weak self] in self?.leaveLink() })
        isAskingForLink = panel.show(field, size: LinkField.size, line: index)
    }

    private func finishLink(_ address: String?) {
        guard isAskingForLink else { return }
        takeKeyboard()
        isAskingForLink = false
        panel.close()
        if let address { press(.link(address)) }
    }

    /// The keyboard went on to something else than this text.
    private func leaveLink() {
        guard isAskingForLink else { return }
        isAskingForLink = false
        panel.close()
        if !isWriting { actions?.end() }
    }

    /// An address in a text from somewhere else must not start a program or open a file.
    func openLink(_ url: URL) {
        guard let scheme = url.scheme?.lowercased(), ["http", "https", "mailto", "tel"].contains(scheme) else { return }
        open(url)
    }
}

// MARK: VoiceOver

/// It reads the text without the marks and says the kind of every block, such as "Checkbox, done". The places it asks
/// about are in that text.
extension EditorTextView {
    var spoken: SpokenText {
        if let spokenText { return spokenText }
        let new = SpokenText(page.document)
        spokenText = new
        return new
    }

    func source(_ range: NSRange) -> NSRange { Range(range).map { NSRange(spoken.source($0)) } ?? range }

    func spoken(_ range: NSRange) -> NSRange { Range(range).map { NSRange(spoken.spoken($0)) } ?? range }

    /// What ticking the checkbox at the cursor is called, and its line; nil when there is none.
    var spokenTick: (name: String, line: Int)? {
        let index = page.document.line(at: selectedPlaces.lowerBound)
        guard case .checkbox(let isDone) = page.document.lines[index].kind else { return nil }
        return (Self.tickName(isDone: isDone), index)
    }

    static func tickName(isDone: Bool) -> String { isDone ? "Mark as Not Done" : "Mark as Done" }
}
