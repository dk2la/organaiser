@testable import OrganaiserCore
import Testing

/// Text, cursor and keys go in; text and cursor come out.
struct MarkdownTypingTests {
    private func typed(_ text: String, into page: String = "|", hasTitle: Bool = false) -> String {
        var page = EditorPage(page, hasTitle: hasTitle)
        page.type(text)
        return page.shown
    }

    private func pressed(_ key: EditorKey, in page: String, hasTitle: Bool = false) -> String {
        var page = EditorPage(page, hasTitle: hasTitle)
        page.press(key)
        return page.shown
    }

    // MARK: Marks as they are typed

    @Test(arguments: [
        ("# a", "# a|", "h1: a"), ("## a", "## a|", "h2: a"), ("- a", "- a|", "•: a"), ("* a", "* a|", "•: a"),
        ("1. a", "1. a|", "1.: a"), ("[] a", "- [ ] a|", "[ ]: a"), ("[]a", "- [ ] a|", "[ ]: a"),
        ("[ ] a", "- [ ] a|", "[ ]: a"), ("[x] a", "- [x] a|", "[x]: a"), ("- [] a", "- [ ] a|", "[ ]: a"),
        ("> a", "> a|", ">text: a"), ("```a", "```\na|\n```", "code: a"), ("**a** b", "**a** b|", "text: a b"),
        ("`a` b", "`a` b|", "text: a b"), ("---a", "---\na|", "rule: "), ("***a***", "***a***|", "text: a"),
        ("5 > 3", "5 > 3|", "text: 5 > 3"), ("a # b", "a # b|", "text: a # b")
    ])
    func typingMarks(keys: String, text: String, shown: String) {
        var page = EditorPage("|")
        page.type(keys)
        #expect(page.shown == text)
        #expect(page.editor.document.described[0] == shown)
    }

    @Test func theTitleTakesNoMarks() {
        #expect(typed("[] a\n[] b", hasTitle: true) == "[] a\n- [ ] b|")
    }

    @Test func codeTakesNoMarks() {
        #expect(typed("```[] **a** \nb") == "```\n[] **a** \nb|\n```")
    }

    @Test func typingInFrontOfText() {
        #expect(typed("[] ", into: "|a\nb") == "- [ ] |a\nb")
        #expect(typed("```", into: "|a\nb") == "```\n|a\n```\nb")
        #expect(typed("> ```", into: "|") == "> ```\n> |\n> ```")
    }

    // MARK: Return

    @Test(arguments: [
        ("a|b", "a\n|b"), ("- a|", "- a\n- |"), ("- a|b", "- a\n- |b"), ("* a|", "* a\n* |"), ("1. a|", "1. a\n2. |"),
        ("9) a|", "9) a\n10) |"), ("- [x] a|", "- [x] a\n- [ ] |"), ("- [x] a|b", "- [x] a\n- [ ] |b"),
        ("1. [ ] a|", "1. [ ] a\n2. [ ] |"), ("# a|", "# a\n|"), ("# a|b", "# a\n|b"), ("# |a", "\n# |a"),
        ("# |", "# \n|"),
        ("> a|", "> a\n|"), ("  - a|", "  - a\n  - |"), ("- a\n  b|", "- a\n  b\n- |"), ("> - a|", "> - a\n> - |"),
        ("- |", "|"), ("1. |", "|"), ("- [ ] |", "|"), ("> |", "|"), ("- a\n  - |", "- a\n- |"),
        ("1. a\n   1. |", "1. a\n2. |"), ("---|", "---\n|"), ("a\r\nb|", "a\r\nb\r\n|"), ("‹ab›c", "\n|c")
    ])
    func returnKey(before: String, after: String) {
        #expect(pressed(.return, in: before) == after)
    }

    @Test(arguments: [
        ("```\na|\n```", "```\na\n|\n```"), ("```\na\n|\n```\nb", "```\na\n```\n|\nb"), ("```\n|\n```\nb", "|\nb"),
        ("```\na\n|\nb\n```", "```\na\n\n|\nb\n```"), ("```\na\n|", "```\na\n```\n|"), ("```|\n```", "|"),
        ("```|", "|"),
        ("- a\n  ```\n  b|\n  ```", "- a\n  ```\n  b\n  |\n  ```")
    ])
    func returnInCode(before: String, after: String) {
        #expect(pressed(.return, in: before) == after)
    }

    @Test(arguments: [
        ("**a|b**", "**a**\n**|b**"), ("**a |b**", "**a** \n**|b**"), ("**a| b**", "**a**\n| **b**"),
        ("**ab|**", "**ab**\n|"),
        ("**ab**|", "**ab**\n|"), ("- *a|b* c", "- *a*\n- *|b* c"), ("[a|b](c)", "[a](c)\n[|b](c)"),
        ("`a|b`", "`a`\n`|b`"),
        ("a |**b**", "a \n|**b**")
    ])
    func returnInAFormattedText(before: String, after: String) {
        // The cursor may be before or after marks that look the same.
        var page = EditorPage(before)
        page.press(.return)
        let expected = EditorPage(after)
        #expect(page.editor.document.text == expected.editor.document.text)
        let (place, expectedPlace) = (page.editor.selection.lowerBound, expected.editor.selection.lowerBound)
        #expect(page.editor.document.isSamePlace(place, expectedPlace))
    }

    @Test(arguments: [
        ("- a|b", "- a\n  |b"), ("1. a|", "1. a\n   |"), ("- [x] a|", "- [x] a\n  |"), ("> a|", "> a\n> |"),
        ("# a|", "# a\n|"),
        ("a|", "a\n|"), ("```\na|\n```", "```\na\n|\n```"), ("  - a|", "  - a\n    |"), ("---|", "---\n|")
    ])
    func shiftReturn(before: String, after: String) {
        #expect(pressed(.lineBreak, in: before) == after)
    }

    @Test func returnInTheTitle() {
        #expect(pressed(.return, in: "Pl|an", hasTitle: true) == "Pl\n|an")
        #expect(pressed(.return, in: "- a|", hasTitle: true) == "- a\n|")
    }

    // MARK: Backspace

    @Test(arguments: [
        ("# |a", "|a"), ("- |a", "|a"), ("1. |a", "|a"), ("- [x] |a", "|a"), ("> |a", "|a"), ("> - |a", "> |a"),
        ("  - |a", "|a"),
        ("---|", "|"), ("---\n|a", "|a"), ("```\n|a\nb\n```", "|a\nb"), ("```x\n|a\r\nb\n```\nc", "|a\r\nb\nc"),
        ("```\na\n|b\n```", "```\na|b\n```"), ("```|\n```", "|"),
        ("```\na\n```\n|b", "```\na|b\n```"), ("```\na\n```\n|", "```\na|\n```"), ("```\n```\n|b", "```\n|b\n```"),
        ("a\n|b", "a|b"), ("- a\n|b", "- a|b"), ("- a\n  |b", "- a|b"), ("a\r\n|b", "a|b"), ("|a", "|a"), ("a|", "|"),
        ("👩‍👩‍👧|", "|"), ("é|", "|"), ("‹a›b", "|b")
    ])
    func backspace(before: String, after: String) {
        #expect(pressed(.backspace, in: before) == after)
    }

    @Test(arguments: [
        ("**ab|**", "**a|**"), ("**ab**|", "**a**|"), ("**a|**", "|"), ("**a**|", "|"), ("**a b|**", "**a** |"),
        ("**|ab**", "**|ab**"),
        ("x**|ab**", "|**ab**"), ("`a|`", "|"), ("[a|](b)", "|"), ("[ab](c)|", "[a](c)|"), (#"\*|"#, "|"),
        ("***a|***", "|"),
        ("x **a** |y", "x **a**|y")
    ])
    func backspaceAtMarks(before: String, after: String) {
        #expect(pressed(.backspace, in: before) == after)
    }

    @Test(arguments: [
        ("a|b", "a|"), ("a|\nb", "a|b"), ("a|\n- b", "a|b"), ("|\n# a", "# |a"), ("|**a**b", "|b"), ("a|", "a|"),
        ("a|\n```\nb\nc\n```", "a|b\n```\nc\n```"), ("```\na|\n```\n# b", "```\na|b\n```"),
        ("a|\n```\nb\n```\nc", "a|b\nc")
    ])
    func forwardDelete(before: String, after: String) {
        #expect(pressed(.forwardDelete, in: before) == after)
    }

    // MARK: Selections

    @Test(arguments: [
        ("**a‹b› c**", "**a| c**"), ("**a‹b** c›d", "**a|**d"), ("a‹b **c›d**", "a|**d**"),
        ("**a‹b** *c›d*", "**a|***d*"),
        ("‹**a**›", "|"), ("x ‹**a**› y", "x | y"), ("**a‹b** **c›d**", "**a|d**"), ("[a‹b](c) d›", "[a|](c)"),
        ("- a‹b\n- [x] c›d", "- a|d"), ("# a‹b\nc\n> d›e", "# a|e"), ("- ‹a\n- b\n- ›c", "- |c"),
        ("- ‹a\n# ›b", "# |b"),
        ("a\n- ‹b›\nc", "a\n- |\nc"), ("‹# a\n- b›", "|"), ("‹# a›", "|"), ("**a ‹b›**", "**a** |"),
        ("**‹a› b**", "| **b**")
    ])
    func deletingASelection(before: String, after: String) {
        #expect(pressed(.clear, in: before) == after)
    }

    @Test(arguments: [
        ("a‹b\n```\nc›d\ne\n```", "a|d\n```\ne\n```"), ("a‹b\n```\nc›d\n```\ne", "a|d\ne"),
        ("```\na‹b\n```\nc›d", "```\na|d\n```"), ("```\n‹a\n```\n# ›b", "# |b"),
        ("```\na\n‹b\n```\n# ›c", "```\na\n```\n# |c"),
        ("a\n‹b\n```\n›c\n```", "a\n```\n|c\n```"),
        ("```\na‹b\n```\nx\n~~~\nc›d\ne\n~~~", "```\na|d\n```\n~~~\ne\n~~~"),
        ("a‹b\n```\nc\n```\nd›e", "a|e"), ("```\na‹b\nc›d\n```", "```\na|d\n```")
    ])
    func deletingASelectionWithCode(before: String, after: String) {
        #expect(pressed(.clear, in: before) == after)
    }

    @Test func deletingFromTheTitleKeepsIt() {
        #expect(pressed(.clear, in: "Pl‹an\n- [ ] **a› b**", hasTitle: true) == "Pl| b")
        #expect(pressed(.clear, in: "‹Plan\n- a›", hasTitle: true) == "|")
        #expect(pressed(.backspace, in: "Plan\n|a", hasTitle: true) == "Plan|a")
    }

    @Test func typingOverASelection() {
        #expect(typed("x", into: "**a‹b** c›d") == "**ax|**d")
        #expect(typed("x", into: "- ‹a\n- b›") == "- x|")
        #expect(typed("x", into: "‹# a›") == "x|")
    }

    // MARK: Going on in a format

    @Test func aSpaceAtTheEndOfABoldTextDoesNotEndIt() {
        var page = EditorPage("**ab|** c")
        page.press(.text(" "))
        #expect(page.shown == "**ab** | c")
        page.type("d e")
        #expect(page.shown == "**ab d e|** c")
    }

    @Test func afterMovingAwayTheFormatIsOver() {
        var page = EditorPage("**ab|**")
        page.press(.text(" "))
        page.editor.select(0..<0)
        page.editor.select(7..<7)
        page.type("c")
        #expect(page.shown == "**ab** c|")
    }

    @Test func aFinishedFormatIsLeft() {
        #expect(typed("**a** b *c* d `e` f") == "**a** b *c* d `e` f|")
    }

    // MARK: Moving

    @Test func theCursorSkipsWhatIsNotShown() {
        var page = EditorPage("|a\n- [ ] **b** c")
        var places: [String] = []
        for _ in 0..<6 {
            page.move(1)
            places.append(page.shown)
        }
        #expect(places == [
            "a|\n- [ ] **b** c", "a\n- [ ] **|b** c", "a\n- [ ] **b|** c", "a\n- [ ] **b** |c", "a\n- [ ] **b** c|",
            "a\n- [ ] **b** c|"
        ])
        for expected in places.dropLast(2).reversed() {
            page.move(-1)
            #expect(page.shown == expected)
        }
    }

    @Test func theCursorGoesOverCode() {
        var page = EditorPage("a|\n```\nb\n```\nc")
        page.move(1)
        #expect(page.shown == "a\n```\n|b\n```\nc")
        page.move(2)
        #expect(page.shown == "a\n```\nb\n```\n|c")
        page.move(-1)
        #expect(page.shown == "a\n```\nb|\n```\nc")
        page.move(-2)
        #expect(page.shown == "a|\n```\nb\n```\nc")
    }

    @Test func codeInATextHasAPlaceOnBothSides() {
        var page = EditorPage("`a`| b")
        page.move(-1)
        #expect(page.shown == "`a|` b")
        page.move(-1)
        #expect(page.shown == "`|a` b")
        page.move(-1)
        #expect(page.shown == "|`a` b")
    }

    @Test(arguments: [
        ("- a", 0, 2), ("a\n- b", 3, 4), ("```\na\n```", 1, 4), ("```\na\n```", 7, 5), ("[a](b) c", 3, 6),
        ("**a**", 5, 3)
    ])
    func aClickGoesToThePlaceThatIsSeen(text: String, click: Int, place: Int) {
        #expect(MarkdownDocument(text, hasTitle: false).stop(near: click) == place)
    }
}
