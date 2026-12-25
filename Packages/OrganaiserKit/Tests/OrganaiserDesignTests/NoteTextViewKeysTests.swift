#if canImport(AppKit)
import AppKit
@testable import OrganaiserCore
@testable import OrganaiserDesign
import Testing

/// The Mac text view of an open Note: moving, deleting, the pasteboard, the mouse, the menu and VoiceOver.
@MainActor
struct NoteTextViewKeysTests {
    private let page = ShownText()
    private var view: NoteTextView { page.view }

    // MARK: Moving and deleting

    @Test(arguments: [
        ("t\na **|b**", "t\na| **b**"), ("t\n- |a", "t|\n- a"), ("t\n[a](https://b.c/d)| e", "t\n|[a](https://b.c/d) e")
    ])
    func leftSkipsTheMarks(before: String, after: String) {
        page.show(before)
        view.moveLeft(nil)
        #expect(page.shown == after)
    }

    @Test(arguments: [
        ("t|\n- [ ] a", "t\n- [ ] |a"), ("t\n[a|](https://b.c/d) e", "t\n[a](https://b.c/d) |e"),
        ("t\na\\|*b", "t\na\\*|b")
    ])
    func rightSkipsTheMarks(before: String, after: String) {
        page.show(before)
        view.moveRight(nil)
        #expect(page.shown == after)
    }

    @Test func upAndDownSkipTheBackticksAroundCode() {
        page.show("ttt\naaa|\n```\nbbb\n```\nccc")
        view.moveDown(nil)
        #expect(view.page.document.line(at: view.selectedRange().location) == 3)
        view.moveDown(nil)
        #expect(view.page.document.line(at: view.selectedRange().location) == 5)
        view.moveUp(nil)
        #expect(view.page.document.line(at: view.selectedRange().location) == 3)
    }

    @Test func wordsAndLinesAreDeletedWithTheirMarks() {
        page.show("t\none **two**|")
        view.deleteWordBackward(nil)
        #expect(page.shown == "t\none |")
        page.show("t\n- [ ] one|")
        view.deleteToBeginningOfLine(nil)
        #expect(page.shown == "t\n- [ ] |")
        view.deleteWordBackward(nil)
        #expect(page.shown == "t\n|")
    }

    @Test func aCursorCannotBePutBetweenMarks() {
        page.show("t\n- [ ] a **b**")
        view.setSelectedRange(NSRange(location: 3, length: 0))
        #expect(page.shown == "t\n- [ ] |a **b**")
        view.setSelectedRange(NSRange(location: 2, length: 4))
        #expect(page.shown == "t\n- [ ] |a **b**")
    }

    // MARK: Pasteboard

    @Test func copyingGivesMarkdownAndPastingTakesIt() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        page.show("t\n- [x] a **‹b›** c\n")
        pasteboard.declareTypes([.string], owner: nil)
        #expect(view.writeSelection(to: pasteboard, type: .string))
        #expect(pasteboard.string(forType: .string) == "**b**")

        pasteboard.declareTypes([.string], owner: nil)
        pasteboard.setString("# x\n- y", forType: .string)
        view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
        #expect(view.readSelection(from: pasteboard, type: .string))
        #expect(page.shown == "t\n- [x] a **b** c\n# x\n- y|")
    }

    // MARK: The mouse and the menu

    @Test func aClickBesideATaskTicksItAndSavesThat() throws {
        var events: [String] = []
        view.actions = NoteTextEditor.Actions(
            type: { events.append($0) }, begin: {}, end: { events.append("end") }, escape: {}, cursorIsPlaced: {})
        page.show("t\n- [ ] a\n  - [ ] b\nc")
        _ = view.height(for: 628)
        let (first, second) = (view.layout.rect(ofLine: 1), view.layout.rect(ofLine: 2))
        #expect(view.checkbox(at: NSPoint(x: 10, y: first.midY)) == 1)
        #expect(view.checkbox(at: NSPoint(x: 30, y: first.midY)) == nil)
        #expect(view.checkbox(at: NSPoint(x: 10, y: second.midY)) == nil)
        #expect(view.checkbox(at: NSPoint(x: 36, y: second.midY)) == 2)
        #expect(view.checkbox(at: NSPoint(x: 10, y: view.layout.rect(ofLine: 3).midY)) == nil)

        view.tick(1)
        #expect(events == ["t\n- [x] a\n  - [ ] b\nc", "end"])
    }

    @Test func escapeIsReportedAfterTheMenuIsClosed() {
        var escaped = false
        view.actions = NoteTextEditor.Actions(
            type: { _ in }, begin: {}, end: {}, escape: { escaped = true }, cursorIsPlaced: {})
        page.type("t\n/head")
        #expect(view.page.editor.menu?.hits.map(\.name) == ["Heading", "Subheading"])
        view.cancelOperation(nil)
        #expect(!escaped)
        #expect(view.page.editor.menu == nil)
        view.cancelOperation(nil)
        #expect(escaped)
    }

    @Test func theMenuIsUsedWithTheArrowsAndReturn() {
        page.type("t\n/head")
        view.moveDown(nil)
        view.insertNewline(nil)
        #expect(page.shown == "t\n## |")
    }

    // MARK: Descriptions

    @Test func aDescriptionHasNoTitleAndStartsWithAnyBlock() {
        let page = ShownText(.description)
        page.show("|")
        page.type("- one")
        page.view.insertNewline(nil)
        page.type("two")
        #expect(page.shown == "- one\n- two|")
        #expect((page.attribute(.font, at: 2) as NSFont?)?.pointSize == 15.5)
        #expect(page.view.accessibilityLabel() == "Description")
    }

    @Test func tabLeavesADescriptionUnlessItMovesAnItem() {
        let page = ShownText(.description)
        for (text, isMoved) in [("text|", false), ("- one|", false), ("- one\n- two|", true)] {
            page.show(text)
            #expect(page.view.usesTab(back: false) == isMoved)
        }
        page.show("- one\n  - two|")
        #expect(page.view.usesTab(back: true))
        #expect(page.shown == "- one\n  - two|")
    }

    // MARK: VoiceOver

    @Test func voiceOverReadsTheKindOfABlock() throws {
        page.show("Plan\n## When\n- [x] done **now**\n- [ ] open|")
        #expect(view.accessibilityValue()
            == "Plan\nSubheading, When\nCheckbox, done, done now\nCheckbox, not done, open")
        let selected = view.accessibilitySelectedTextRange()
        #expect(selected == NSRange(location: view.accessibilityNumberOfCharacters(), length: 0))
        #expect(view.accessibilityString(for: NSRange(location: 5, length: 10)) == "Subheading")
        let action = try #require(view.accessibilityCustomActions()?.first)
        #expect(action.name == "Mark as Done")
        #expect(action.handler?() == true)
        #expect(page.shown.hasSuffix("- [x] open|"))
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
            { $0.insertNewline(nil) }, { $0.insertLineBreak(nil) }, { $0.deleteBackward(nil) },
            { $0.deleteForward(nil) },
            { $0.deleteWordBackward(nil) }, { $0.deleteWordForward(nil) }, { $0.deleteToEndOfParagraph(nil) },
            { $0.moveLeft(nil) }, { $0.moveRight(nil) }, { $0.moveUp(nil) }, { $0.moveDown(nil) },
            { $0.moveWordLeft(nil) }, { $0.moveWordRight(nil) }, { $0.moveRightAndModifySelection(nil) },
            { $0.moveLeftAndModifySelection(nil) }, { $0.moveWordRightAndModifySelection(nil) },
            { $0.moveDownAndModifySelection(nil) }, { $0.press(.bold) }, { $0.press(.italic) }, { $0.press(.tick) },
            { $0.press(.tab) }, { $0.press(.backTab) }, { $0.press(.link("https://c.d")) }, { $0.undo.undo() },
            { $0.undo.redo() }, { $0.press(.paste("x\n- y")) }, { $0.transpose(nil) }, { $0.uppercaseWord(nil) }
        ]
        let texts = ["a", " ", "*", "**b**", "`", "[] ", "- ", "/", "я", "😀", "#", "> "]
        for _ in 0..<12 {
            page.show(start)
            let length = (view.string as NSString).length
            view.setSelectedRange(NSRange(location: random(length + 1), length: 0))
            for _ in 0..<40 {
                if random(3) == 0 { page.type(texts[random(texts.count)]) } else { keys[random(keys.count)](view) }
                _ = page.shown
                #expect(NSMaxRange(view.selectedRange()) <= (view.string as NSString).length)
            }
            for _ in 0..<200 where view.undo.canUndo { view.undo.undo() }
            #expect(view.string == start)
        }
    }
}
#endif
