#if canImport(AppKit)
import AppKit
@testable import OrganaiserDesign
import Testing

/// The Mac text view of an open Note, without a window.
@MainActor
struct NoteTextViewTests {
    private let view = NoteTextView.make()

    private func size(at location: Int) -> CGFloat? {
        (view.textStorage?.attribute(.font, at: location, effectiveRange: nil) as? NSFont)?.pointSize
    }

    @Test func askingAboutAnotherWidthDoesNotWrapTheTextThere() {
        view.setFrameSize(NSSize(width: 700, height: 300))
        view.show("Plan\n" + String(repeating: "word ", count: 200))
        let narrow = view.height(for: 120)

        #expect(view.textContainer?.size.width == 700)
        #expect(view.height(for: 700) < narrow)
    }

    @Test func onlyTheFirstLineIsSetAsTheTitle() throws {
        view.insertText("Plan", replacementRange: NSRange(location: 0, length: 0))
        let title = try #require(size(at: 0))
        view.insertText("\n", replacementRange: NSRange(location: 4, length: 0))
        view.insertText("text", replacementRange: NSRange(location: 5, length: 0))
        #expect(size(at: 0) == title)
        #expect(try #require(size(at: 5)) < title)

        // The lines are joined, and split again.
        view.insertText("", replacementRange: NSRange(location: 4, length: 1))
        #expect(size(at: 4) == title)
        view.insertText("\n", replacementRange: NSRange(location: 4, length: 0))
        #expect(try #require(size(at: 5)) < title)
    }

    @Test func aTextFromElsewhereKeepsTheCursorInTheTextAndIsNotTyped() {
        var typed: [String] = []
        view.actions = NoteTextEditor.Actions(
            type: { typed.append($0) }, begin: {}, end: {}, escape: {}, cursorIsPlaced: {})
        view.show("Plan\nlong text")
        view.setSelectedRange(NSRange(location: 14, length: 0))
        view.show("Plan")

        #expect(view.selectedRange() == NSRange(location: 4, length: 0))
        #expect(typed.isEmpty)
        view.insertText("s", replacementRange: NSRange(location: 4, length: 0))
        #expect(typed == ["Plans"])
    }

    @Test func escapeIsReported() {
        var escaped = false
        view.actions = NoteTextEditor.Actions(
            type: { _ in }, begin: {}, end: {}, escape: { escaped = true }, cursorIsPlaced: {})
        view.cancelOperation(nil)
        #expect(escaped)
    }
}
#endif
