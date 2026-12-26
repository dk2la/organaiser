#if canImport(UIKit)
@testable import OrganaiserCore
@testable import OrganaiserDesign
import Testing
import UIKit

/// The iPhone's text view of Notes and descriptions: typing, deleting, undoing, touches and VoiceOver.
@MainActor
struct PhoneNoteTextViewTests {
    private let page = ShownText()
    private var view: NoteTextView { page.view }

    /// What the keyboard does: it asks first. A correction or a paste replaces another part than the selection.
    private func keyboard(_ view: NoteTextView, replaces range: NSRange? = nil, with text: String) {
        let range = range ?? view.selectedRange
        guard view.textView(view, shouldChangeTextIn: range, replacementText: text),
              let start = view.position(from: view.beginningOfDocument, offset: range.location),
              let end = view.position(from: start, offset: range.length),
              let place = view.textRange(from: start, to: end) else { return }
        view.replace(place, withText: text)
    }

    private func undo() { view.undoManager?.undo() }
    private func redo() { view.undoManager?.redo() }

    // MARK: Showing

    /// The text view makes its container as high as itself.
    @Test func theTextGrowsWithEveryLine() {
        view.frame = CGRect(x: 0, y: 0, width: 370, height: 32)
        view.layoutIfNeeded()
        var height = view.height(for: 370)
        for _ in 0..<4 {
            page.type("word\n")
            #expect(view.height(for: 370) > height)
            height = view.height(for: 370)
        }
    }

    @Test func theTextFollowsTheTextSizeOfTheSystem() {
        func measures(_ size: UIContentSizeCategory) -> EditorMeasures {
            EditorMeasures(UITraitCollection(preferredContentSizeCategory: size))
        }
        let (usual, largest) = (measures(.large), measures(.accessibilityExtraExtraExtraLarge))
        #expect((usual.text, usual.title, usual.heading) == (17, 28, 22))
        #expect(largest.text > 2 * usual.text)
        #expect(largest.listIndent < 2 * usual.listIndent)
        // The row is not less high than a finger needs with the space to the next one.
        #expect(usual.text * usual.lineHeight + 4 > 31)
    }

    @Test func aTextFromElsewhereIsNotTypedAndCannotBeUndone() {
        var typed: [String] = []
        view.actions = NoteTextEditor.Actions(
            type: { typed.append($0) }, begin: {}, end: {}, escape: {}, cursorIsPlaced: {})
        view.show("Plan\nlong text")
        view.selectedRange = NSRange(location: 14, length: 0)
        view.show("Plan")
        #expect(view.selectedRange == NSRange(location: 4, length: 0))
        #expect(typed.isEmpty)
        #expect(view.undoManager?.canUndo == false)
        page.type("s")
        #expect(typed == ["Plans"])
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
    }

    @Test(arguments: [
        ("t\n- [ ] |a", "t\n|a"), ("t\n**ab|** c", "t\n**a|** c"), ("t\n- ‹a **b›c**", "t\n- **|c**"),
        ("t\na😀|", "t\na|")
    ])
    func backspaceOfTheKeyboardKnowsTheMarks(before: String, after: String) throws {
        page.show(before)
        var range = view.selectedRange
        if range.length == 0 {
            range = (view.text as NSString).rangeOfComposedCharacterSequence(at: range.location - 1)
        }
        keyboard(view, replaces: range, with: "")
        #expect(page.shown == after)
    }

    @Test func aCorrectionKeepsTheFormat() {
        page.show("t\nsee **teh** x|")
        keyboard(view, replaces: NSRange(location: 8, length: 3), with: "the")
        #expect(view.text == "t\nsee **the** x")
        page.show("t\n- teh|")
        keyboard(view, replaces: NSRange(location: 4, length: 3), with: "the")
        keyboard(view, with: " ")
        #expect(page.shown == "t\n- the |")
    }

    @Test func anInputMethodPutsAWordTogether() {
        page.show("t\n- |")
        view.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0))
        view.setMarkedText("かん", selectedRange: NSRange(location: 2, length: 0))
        #expect(view.markedTextRange != nil)
        view.setMarkedText("漢", selectedRange: NSRange(location: 1, length: 0))
        view.unmarkText()
        #expect(page.shown == "t\n- 漢|")
        undo()
        #expect(page.shown == "t\n- |")

        // Over a selection that cuts through marks.
        page.show("t\n**a‹b** c›d")
        view.setMarkedText("x", selectedRange: NSRange(location: 1, length: 0))
        view.unmarkText()
        #expect(page.shown == "t\n**ax|**d")
    }

    @Test func aCursorCannotBePutBetweenMarks() {
        page.show("t\n- [ ] a **b**")
        view.selectedRange = NSRange(location: 3, length: 0)
        #expect(page.shown == "t\n- [ ] |a **b**")
        view.selectedRange = NSRange(location: 2, length: 4)
        #expect(page.shown == "t\n- [ ] |a **b**")
    }

    /// UIKit moves the cursor by one character, and a hidden mark must not hold it.
    @Test func theArrowsGoOverTheMarks() {
        page.show("t\n- a **b**|")
        for expected in ["\n- a **b|**", "\n- a |**b**", "\n- a| **b**", "\n- |a **b**", "|\n- a **b**"] {
            view.selectedRange.location -= 1
            #expect(page.shown == "t" + expected)
        }
        view.selectedRange.location += 1
        #expect(page.shown == "t\n- |a **b**")
        // With Shift.
        view.selectedRange = NSRange(location: view.selectedRange.location - 1, length: 1)
        #expect(page.shown == "t‹\n- ›a **b**")
        page.show("t\nsee [it](https://a.b)|")
        view.selectedRange = NSRange(location: view.textStorage.length - 2, length: 2)
        #expect(page.shown == "t\nsee [i‹t](https://a.b)›")
    }

    /// Typing moves the cursor behind marks, where a finger could not put it. The next movement is one again.
    @Test func afterTypingTheCursorStaysOutOfMarksToo() {
        page.show("t\n- [ ] a **b**|")
        keyboard(view, with: "c")
        view.selectedRange = NSRange(location: 3, length: 0)
        #expect(page.shown == "t\n- [ ] |a **b**c")
        page.type("d")
        view.selectedRange = NSRange(location: 4, length: 0)
        #expect(page.shown == "t\n- [ ] |da **b**c")
        page.type("*e*")
        #expect(page.shown == "t\n- [ ] *e*|da **b**c")
        undo()
        #expect(page.shown == "t\n- [ ] |da **b**c")
        view.selectedRange = NSRange(location: 0, length: 0)
        view.selectedRange = NSRange(location: 4, length: 0)
        #expect(page.shown == "t\n- [ ] |da **b**c")
    }

    // MARK: Undoing

    @Test func undoingTakesBackAWordAndATickButNotTheCursor() {
        page.show("a\n- [ ] b\nend|")
        view.tick(1)
        #expect(page.shown == "a\n- [x] b\nend|")
        undo()
        #expect(page.shown == "a\n- [ ] b\nend|")
        redo()
        #expect(page.shown == "a\n- [x] b\nend|")

        page.show("a\nx|")
        page.type(" one two")
        undo()
        #expect(page.shown == "a\nx one |")
        undo()
        undo()
        #expect(page.shown == "a\nx|")
        #expect(view.undoManager?.canUndo == false)
        for _ in 0..<3 { redo() }
        #expect(page.shown == "a\nx one two|")
    }

    @Test func undoingBringsBackWhatAKeyReplaced() {
        page.show("t\n**a‹b** c›d")
        view.deleteBackward()
        #expect(page.shown == "t\n**a|**d")
        undo()
        #expect(page.shown == "t\n**a‹b** c›d")
        redo()
        #expect(page.shown == "t\n**a|**d")
    }

    // MARK: Touches

    @Test func aFingerNearACheckboxTicksItAndSavesThat() {
        var events: [String] = []
        view.actions = NoteTextEditor.Actions(
            type: { events.append($0) }, begin: {}, end: { events.append("end") }, escape: {}, cursorIsPlaced: {})
        page.show("t\n- [ ] a\n- [ ] b\ntext")
        _ = view.height(for: 628)
        let (first, second) = (view.layout.rect(ofLine: 1), view.layout.rect(ofLine: 2))
        #expect(view.touches.checkbox(at: CGPoint(x: 10, y: first.midY)) == 1)
        #expect(view.touches.checkbox(at: CGPoint(x: -8, y: first.midY)) == 1)
        #expect(view.touches.checkbox(at: CGPoint(x: 10, y: second.midY)) == 2)
        #expect(view.touches.checkbox(at: CGPoint(x: 60, y: first.midY)) == nil)
        // Up to half a finger below the last one, but not at the line after that.
        #expect(view.touches.checkbox(at: CGPoint(x: 10, y: second.midY + 20)) == 2)
        #expect(view.touches.checkbox(at: CGPoint(x: 10, y: view.layout.rect(ofLine: 3).maxY - 2)) == nil)
        view.tick(1)
        #expect(events == ["t\n- [x] a\n- [ ] b\ntext", "end"])
    }

    @Test func aLinkIsFoundOnItsWordsOnly() {
        page.show("t\nsee [the plan](https://a.b/c) now")
        _ = view.height(for: 628)
        let words = view.layout.glyphRange(
            forCharacterRange: NSRange(location: 7, length: 8), actualCharacterRange: nil)
        let place = view.layout.boundingRect(forGlyphRange: words, in: view.textContainer)
        #expect(view.touches.target(at: CGPoint(x: place.midX, y: place.midY))
            == URL(string: "https://a.b/c").map(EditorTouches.Target.link))
        #expect(view.touches.target(at: CGPoint(x: 5, y: place.midY)) == nil)
        #expect(view.touches.target(at: CGPoint(x: 600, y: place.midY)) == nil)
    }

    // MARK: VoiceOver

    @Test func voiceOverReadsBlocksAndTicksThem() throws {
        page.show("Plan\n## When\n- [ ] open\n[plan](https://a.b)")
        _ = view.height(for: 628)
        let blocks = try #require(view.accessibilityElements as? [EditorBlockElement])
        #expect(blocks.map(\.accessibilityLabel) == ["Plan", "Subheading, When", "Checkbox, not done, open", "plan"])
        #expect(blocks[1].accessibilityTraits == .header)
        #expect(blocks[3].accessibilityCustomActions?.map(\.name) == ["Open plan"])
        #expect(blocks[2].accessibilityHint == "Mark as Done")
        #expect(blocks[2].accessibilityActivate())
        #expect(view.text.contains("- [x] open"))
        let ticked = try #require(view.accessibilityElements as? [EditorBlockElement])
        #expect(ticked[2].accessibilityLabel == "Checkbox, done, open")
    }

    // MARK: Random keys

    /// Whatever is pressed, the editor and the view know the same text, and undoing everything brings the text back.
    @Test(arguments: 0..<6)
    func theViewAndTheEditorStayTogether(part: Int) {
        var seed = UInt64(part + 1)
        func random(_ count: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((seed >> 33) % UInt64(count))
        }
        let start = "Title\n- [ ] one **two** three\n\n```\ncode\n```\n> quote [link](https://a.b) 😀\n1. a\n2. b"
        let keys: [(NoteTextView) -> Void] = [
            { $0.insertText("\n") }, { $0.press(.lineBreak) }, { $0.deleteBackward() }, { $0.press(.bold) },
            { $0.press(.italic) }, { $0.press(.tick) }, { $0.press(.tab) }, { $0.press(.backTab) },
            { $0.press(.link("https://c.d")) }, { $0.undoManager?.undo() }, { $0.undoManager?.redo() },
            { $0.press(.paste("x\n- y")) }, { $0.press(.block(BlockMenu.entries[random(8)])) },
            { $0.selectedRange.location = random($0.textStorage.length + 1) },
            {
                let ends = [random($0.textStorage.length + 1), random($0.textStorage.length + 1)].sorted()
                $0.selectedRange = NSRange(ends[0]..<ends[1])
            },
            {
                $0.setMarkedText("か", selectedRange: NSRange(location: 1, length: 0))
                $0.setMarkedText("漢字", selectedRange: NSRange(location: 2, length: 0))
                $0.unmarkText()
            },
            { view in
                let place = (view.text as NSString).rangeOfComposedCharacterSequences(
                    for: NSRange(location: random(view.textStorage.length + 1), length: 0))
                keyboard(view, replaces: place, with: "word ")
            }
        ]
        let texts = ["a", " ", "*", "**b**", "`", "[] ", "- ", "/", "я", "😀", "#", "> "]
        for _ in 0..<12 {
            page.show(start)
            view.selectedRange = NSRange(location: random(view.textStorage.length + 1), length: 0)
            for _ in 0..<40 {
                switch random(4) {
                case 0: page.type(texts[random(texts.count)])
                case 1: keyboard(view, with: texts[random(texts.count)])
                default: keys[random(keys.count)](view)
                }
                _ = page.shown
                #expect(NSMaxRange(view.selectedRange) <= view.textStorage.length)
            }
            for _ in 0..<400 where view.undoManager?.canUndo == true { undo() }
            #expect(view.text == start)
        }
    }
}
#endif
