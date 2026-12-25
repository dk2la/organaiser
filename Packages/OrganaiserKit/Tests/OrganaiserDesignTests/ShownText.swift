@testable import OrganaiserCore
@testable import OrganaiserDesign
import SwiftUI
import Testing

/// The text view of the Mac or the iPhone with a text in it, without a window. In a text `|` is the cursor, and `‹` and
/// `›` are the ends of the selection.
@MainActor
struct ShownText {
    let view: NoteTextView

    init(_ kind: EditorKind = .note) { view = .make(kind) }

    #if canImport(AppKit)
    private var text: String { view.string }
    private var selection: NSRange { view.selectedRange() }

    /// Not where a selection is or where a key types.
    static let atSelection = NSRange(location: NSNotFound, length: 0)

    func type(_ text: String) {
        for character in text { view.insertText(String(character), replacementRange: Self.atSelection) }
    }

    func attribute<Value>(_ key: NSAttributedString.Key, at place: Int) -> Value? {
        view.textStorage?.attribute(key, at: place, effectiveRange: nil) as? Value
    }
    #else
    private var text: String { view.text }
    private var selection: NSRange { view.selectedRange }

    func type(_ text: String) {
        for character in text { view.insertText(String(character)) }
    }

    func attribute<Value>(_ key: NSAttributedString.Key, at place: Int) -> Value? {
        view.textStorage.attribute(key, at: place, effectiveRange: nil) as? Value
    }
    #endif

    func show(_ marked: String) {
        let text = marked.filter { !"|‹›".contains($0) }
        view.frame = CGRect(x: 0, y: 0, width: 628, height: 600)
        view.show(text)
        func place(_ mark: Character) -> Int? {
            marked.firstIndex(of: mark).map { marked[..<$0].filter { !"|‹›".contains($0) }.utf16.count }
        }
        if let cursor = place("|") {
            view.selectAsItIs(NSRange(location: cursor, length: 0))
        } else if let start = place("‹"), let end = place("›") {
            view.selectAsItIs(NSRange(start..<end))
        }
        view.page.editor.select(view.selectedPlaces)
    }

    /// The text with the cursor, and a check that the editor knows the same text and selection as the view.
    var shown: String {
        #expect(view.page.document.lines == MarkdownDocument(self.text, hasTitle: view.kind.hasTitle).lines)
        #expect(view.page.document.units == Array(self.text.utf16))
        let (text, range) = (self.text as NSString, selection)
        let (before, after) = (text.substring(to: range.location), text.substring(from: NSMaxRange(range)))
        if range.length == 0 { return before + "|" + after }
        return before + "‹" + text.substring(with: range) + "›" + after
    }
}
