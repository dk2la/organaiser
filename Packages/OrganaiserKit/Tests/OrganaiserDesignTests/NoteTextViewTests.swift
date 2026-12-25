#if canImport(AppKit)
import AppKit
@testable import OrganaiserCore
@testable import OrganaiserDesign
import Testing

/// The Mac text view of an open Note: how it shows a text and what typing does.
@MainActor
struct NoteTextViewTests {
    private let page = ShownText()
    private var view: NoteTextView { page.view }

    // MARK: Showing

    @Test func askingAboutAnotherWidthDoesNotWrapTheTextThere() {
        view.setFrameSize(NSSize(width: 700, height: 300))
        view.show("Plan\n" + String(repeating: "word ", count: 200))
        let narrow = view.height(for: 120)

        #expect(view.textContainer?.size.width == 700)
        #expect(view.height(for: 700) < narrow)
    }

    @Test func onlyTheFirstLineIsSetAsTheTitle() throws {
        func size(at place: Int) -> CGFloat? { (page.attribute(.font, at: place) as NSFont?)?.pointSize }
        page.type("Plan\ntext")
        #expect(size(at: 0) == 27)
        #expect(size(at: 5) == 15.5)

        // The lines are joined, and split again.
        view.insertText("", replacementRange: NSRange(location: 4, length: 1))
        #expect(view.string == "Plantext")
        #expect(size(at: 4) == 27)
        view.insertText("\n", replacementRange: NSRange(location: 4, length: 0))
        #expect(size(at: 5) == 15.5)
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
        page.type("s")
        #expect(typed == ["Plans"])
    }

    /// The heights of the blocks in the prototype.
    @Test func theLinesAreAsHighAsInThePrototype() throws {
        page.show("Title\ntext\n# a\n## b\n- [ ] c\n> d\n```\ncode\n```\ne")
        _ = view.height(for: 628)
        let heights = view.page.document.lines.indices.map { Double(view.layout.rect(ofLine: $0).height) }
        let expected = [45.75, 29.11, 50.4, 41.54, 29.11, 29.11, 8, 21.6, 8, 29.11]
        #expect(zip(heights, expected).allSatisfy { abs($0 - $1) < 0.01 }, "\(heights)")
    }

    /// A line is as wide as what is seen of it, after the space for its bullet, checkbox or bar.
    @Test(arguments: [
        ("[word](https://example.com/a/b)", "word", 0.0), ("\\*word", "*word", 0), ("- [ ] word", "word", 26),
        ("> word", "word", 17), ("> - word", "word", 43), ("a *b*", "a b", 0)
    ])
    func theMarksTakeNoRoom(line: String, seen: String, indent: Double) throws {
        let container = try #require(view.textContainer)
        func edge(_ text: String) -> CGFloat {
            page.show("\n" + text)
            _ = view.height(for: 628)
            let line = NSRange(location: 1, length: (view.string as NSString).length - 1)
            let glyphs = view.layout.glyphRange(forCharacterRange: line, actualCharacterRange: nil)
            return view.layout.boundingRect(forGlyphRange: glyphs, in: container).maxX
        }
        #expect(abs(edge(line) - edge(seen) - indent) < 0.5)
    }

    // MARK: Typing

    @Test func typedMarksBecomeBlocksAndFormats() {
        page.type("Plan\n[] milk")
        #expect(page.shown == "Plan\n- [ ] milk|")
        #expect(page.attribute(.hiddenMark, at: 5) == HiddenMark.gone.rawValue)
        page.type("\n")
        #expect(page.shown == "Plan\n- [ ] milk\n- [ ] |")
        page.type("\n**bold** x")
        #expect(page.shown == "Plan\n- [ ] milk\n**bold** x|")
        #expect((page.attribute(.font, at: 18) as NSFont?) == EditorFont(size: 15.5, weight: 700).platformFont)
        #expect((page.attribute(.font, at: 25) as NSFont?) == EditorFont(size: 15.5).platformFont)
    }

    @Test func undoingTakesBackAWordAndATickButNotTheCursor() {
        page.show("a\n- [ ] b\nend|")
        view.tick(1)
        #expect(page.shown == "a\n- [x] b\nend|")
        view.undo.undo()
        #expect(page.shown == "a\n- [ ] b\nend|")
        view.undo.redo()
        #expect(page.shown == "a\n- [x] b\nend|")
        view.undo.undo()

        page.show("a|")
        page.type("bc")
        view.undo.undo()
        #expect(page.shown == "a|")
        view.undo.redo()
        #expect(page.shown == "abc|")
    }

    @Test func undoingBringsBackWhatAKeyReplaced() {
        page.show("t\n**a‹b** c›d")
        view.deleteBackward(nil)
        #expect(page.shown == "t\n**a|**d")
        view.undo.undo()
        #expect(page.shown == "t\n**a‹b** c›d")
        view.undo.redo()
        #expect(page.shown == "t\n**a|**d")
    }

    @Test func anInputMethodPutsAWordTogether() {
        page.show("t\n- |")
        view.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0), replacementRange: ShownText.atSelection)
        #expect(view.hasMarkedText())
        #expect(view.markedRange() == NSRange(location: 4, length: 1))
        view.setMarkedText(
            "かん", selectedRange: NSRange(location: 2, length: 0), replacementRange: ShownText.atSelection)
        view.insertText("漢", replacementRange: ShownText.atSelection)
        #expect(!view.hasMarkedText())
        #expect(page.shown == "t\n- 漢|")

        // Over a selection that cuts through marks.
        page.show("t\n**a‹b** c›d")
        view.setMarkedText("x", selectedRange: NSRange(location: 1, length: 0), replacementRange: ShownText.atSelection)
        view.unmarkText()
        #expect(page.shown == "t\n**ax|**d")
    }

    /// As when a wrong word is corrected.
    @Test func whatTheSystemReplacesKeepsTheFormat() {
        page.show("t\nsee **teh** x|")
        view.insertText("the", replacementRange: NSRange(location: 8, length: 3))
        #expect(view.string == "t\nsee **the** x")
        // It asks first, and gets a no where the marks need care; then the editor has done it.
        #expect(view.shouldChangeText(in: NSRange(location: 4, length: 5), replacementString: "a") == false)
        #expect(view.string == "t\nsea**he** x")
        _ = page.shown
    }
}
#endif
