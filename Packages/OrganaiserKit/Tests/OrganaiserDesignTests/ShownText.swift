#if canImport(AppKit)
import AppKit
@testable import OrganaiserCore
@testable import OrganaiserDesign
import Testing

/// A Mac text view with a text in it, without a window. In a text `|` is the cursor, and `‹` and `›` are the ends of
/// the selection.
@MainActor
struct ShownText {
    let view: NoteTextView

    init(_ kind: EditorKind = .note) { view = .make(kind) }

    /// Not where a selection is or where a key types.
    static let atSelection = NSRange(location: NSNotFound, length: 0)

    func show(_ marked: String) {
        let text = marked.filter { !"|‹›".contains($0) }
        view.setFrameSize(NSSize(width: 628, height: 600))
        view.show(text)
        func place(_ mark: Character) -> Int? {
            marked.firstIndex(of: mark).map { marked[..<$0].filter { !"|‹›".contains($0) }.utf16.count }
        }
        if let cursor = place("|") {
            view.selectAsItIs(NSRange(location: cursor, length: 0))
        } else if let start = place("‹"), let end = place("›") {
            view.selectAsItIs(NSRange(start..<end))
        }
        view.page.editor.select(Range(view.selectedRange()) ?? 0..<0)
    }

    /// The text with the cursor, and a check that the editor knows the same text and selection as the view.
    var shown: String {
        let (text, range) = (view.string as NSString, view.selectedRange())
        #expect(view.page.document.lines == MarkdownDocument(view.string, hasTitle: view.kind.hasTitle).lines)
        #expect(view.page.document.units == Array(view.string.utf16))
        let (before, after) = (text.substring(to: range.location), text.substring(from: NSMaxRange(range)))
        if range.length == 0 { return before + "|" + after }
        return before + "‹" + text.substring(with: range) + "›" + after
    }

    func type(_ text: String) {
        for character in text { view.insertText(String(character), replacementRange: Self.atSelection) }
    }

    func attribute<Value>(_ key: NSAttributedString.Key, at place: Int) -> Value? {
        view.textStorage?.attribute(key, at: place, effectiveRange: nil) as? Value
    }
}
#endif
