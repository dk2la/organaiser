@testable import OrganaiserCore
import Testing

/// Lists, checkboxes, formats, links, pasting and copying.
struct MarkdownBlocksTests {
    private func pressed(_ key: EditorKey, in page: String, hasTitle: Bool = false) -> String {
        var page = EditorPage(page, hasTitle: hasTitle)
        page.press(key)
        return page.shown
    }

    // MARK: Lists

    @Test(arguments: [
        ("- a\n- b|", "- a\n  - b|"), ("1. a\n2. b|", "1. a\n   1. b|"),
        ("- a\n- b|\n  - c\n- d", "- a\n  - b|\n    - c\n- d"),
        ("- a|", "- a|"), ("- a\n  - b|", "- a\n  - b|"), ("a|", "a|"), ("- a\n\t- b\n- c|", "- a\n\t- b\n\t- c|"),
        ("- a\n- ‹b\n- c›", "- a\n  - ‹b\n  - c›"), ("1. a\n   1. b\n2. c|", "1. a\n   1. b\n   2. c|")
    ])
    func tab(before: String, after: String) {
        #expect(pressed(.tab, in: before) == after)
    }

    @Test(arguments: [
        ("- a\n  - b|", "- a\n- b|"), ("- a\n  - b|\n    - c", "- a\n- b|\n  - c"), ("1. a\n   1. b|", "1. a\n2. b|"),
        ("- a|", "- a|"),
        ("- a\n\t- b|", "- a\n- b|")
    ])
    func shiftTab(before: String, after: String) {
        #expect(pressed(.backTab, in: before) == after)
    }

    @Test(arguments: [
        ("- [ ] a|", "- [x] a|"), ("- [x] a|", "- [ ] a|"), ("- [X] a|", "- [ ] a|"),
        ("- ‹[ ] a\n- [x] b›", "- ‹[x] a\n- [x] b›"),
        ("- [ ] a\n  b|", "- [x] a\n  b|"), ("a|", "a|"), ("- a|", "- a|"), ("> 1. [ ] a|", "> 1. [x] a|")
    ])
    func tickingWithTheKey(before: String, after: String) {
        #expect(pressed(.tick, in: before) == after)
    }

    @Test func aClickTicksOneLineAndLeavesTheCursor() {
        let document = MarkdownDocument("- [ ] a\n- [ ] b", hasTitle: false)
        let edit = document.ticking(line: 1, keeping: 3..<3)
        #expect(edit == TextEdit(11..<12, "x", cursor: 3))
        #expect(MarkdownDocument("a", hasTitle: false).ticking(line: 0, keeping: 0..<0) == nil)
    }

    // MARK: Formats

    @Test(arguments: [
        ("a ‹b› c", "a **‹b›** c"), ("a **‹b›** c", "a ‹b› c"), ("a‹ b ›c", "a **‹b›** c"),
        ("**a ‹b› c**", "**a** ‹b› **c**"),
        ("**a** ‹b›", "**a** **‹b›**"), ("**a ‹b** c›", "**a ‹b c›**"), ("- ‹a\n- b›", "- **‹a**\n- **b›**"),
        ("‹a *b› c*", "**‹a** ***b›** c*"), ("‹a [b](c)›", "**‹a [b›](c)**"), ("```\n‹a›\n```", "```\n‹a›\n```"),
        ("**a|** b", "**a**| b")
    ])
    func bold(before: String, after: String) {
        var page = EditorPage(before)
        page.press(.bold)
        #expect(page.editor.document.text == EditorPage(after).editor.document.text)
    }

    @Test func boldWithoutASelectionIsForTheNextWord() {
        var page = EditorPage("a |")
        page.press(.bold)
        page.type("b c")
        #expect(page.shown == "a **b c|**")
        page.press(.bold)
        page.type(" d")
        #expect(page.shown == "a **b c** d|")
    }

    @Test func italicInBold() {
        var page = EditorPage("**a ‹b›**")
        page.press(.italic)
        #expect(page.editor.document.formats(in: 0) == ["bold: a b", "italic: b"])
        page.press(.italic)
        #expect(page.editor.document.text == "**a b**")
    }

    // MARK: Links

    @Test(arguments: [
        ("a ‹b› c", "b.c/d", "a [b](https://b.c/d) c"), ("‹b›", "https://a.b/(c) d", "[b](https://a.b/%28c%29%20d)"),
        ("[a|](b)", "https://c", "[a](https://c)"), ("[a|](b)", "", "a"),
        ("‹a [b](c)›", "https://d", "[a b](https://d)"),
        ("a|", "https://b", "ahttps://b"), ("a |", "b.c", "a [b.c](https://b.c)"),
        ("‹a›", "d@e.f", "[a](mailto:d@e.f)"),
        ("a **‹b› c**", "https://d", "a **[b](https://d) c**"),
        ("‹a **b› c**", "https://d", "[a **b c**](https://d)"),
        ("https://a|.b", "https://c", "[https://a.b](https://c)"), ("‹a›", "", "a")
    ])
    func link(before: String, address: String, after: String) {
        var page = EditorPage(before)
        page.press(.link(address))
        #expect(page.editor.document.text == after)
    }

    @Test func theLinkAtTheCursor() {
        let document = MarkdownDocument("a [b](https://c) d", hasTitle: false)
        #expect(document.link(at: 3..<3)?.address == "https://c")
        #expect(document.link(at: 3..<4)?.range == 3..<4)
        #expect(document.link(at: 0..<0) == nil)
    }

    // MARK: Pasting

    @Test(arguments: [
        ("a|b", "x", "ax|b"), ("a|b", "x\ny", "ax\ny|b"), ("|", "# a\n- b", "# a\n- b|"),
        ("- |", "- a\n- b", "- a\n- b|"),
        ("- [ ] |", "a\nb", "- [ ] a\n- [ ] b|"), ("1. a|", "b\nc\nd", "1. ab\n2. c\n3. d|"),
        ("- a|", "b\n\nc", "- ab\n\nc|"),
        ("a|", "x\r\ny", "ax\ny|"), ("a\r\nb|", "x\ny", "a\r\nbx\r\ny|"), ("**a|b**", "x\ny", "**a**x\ny|**b**"),
        ("```\na|\n```", "b\nc", "```\nab\nc|\n```"), ("a|\nb", "```\nc", "a```\nc|\nb"),
        ("a|\nb", "x\n```\nc", "ax\n```\nc\n```|\nb"),
        ("|a", "x\n```\nc", "x\n```\nc\n```\n|a"), ("‹a›", "https://b.c", "[‹a›](https://b.c)"),
        ("‹a\nb›", "x", "x|"), ("|\nb", "```\nc", "```\nc\n```|\nb")
    ])
    func paste(before: String, text: String, after: String) {
        #expect(pressed(.paste(text), in: before) == after)
    }

    @Test func pastingCodeWithBackticksIntoCode() {
        #expect(pressed(.paste("```\nb\n```"), in: "a\n```swift\n|\n```\nc") == "a\n````swift\n```\nb\n```|\n````\nc")
    }

    @Test func pastingIntoTheTitle() {
        #expect(pressed(.paste("# Plan\n\n- a"), in: "|", hasTitle: true) == "Plan\n\n- a|")
    }

    // MARK: Copying

    @Test(arguments: [
        ("‹a› b", "a"), ("- ‹a›", "a"), ("‹- a›", "- a"), ("- ‹a\n- b›", "- a\n- b"), ("- a‹b\n- c›d", "b\n- c"),
        ("**a‹b** c›", "**b** c"), ("**a‹ b** c›", " **b** c"), ("**‹a› b**", "**a**"), ("[a‹b›](c)", "[b](c)"),
        ("a‹b\n```\nc›\nd\n```", "b\n```\nc\n```"), ("```\n‹a\nb›\n```", "a\nb"),
        ("```x\na\n‹b\n```\nc›", "```x\nb\n```\nc"),
        ("‹a\n```\nb\n```\n›c", "a\n```\nb\n```\n"), ("- a\n  ```\n  ‹b\n  c›\n  ```", "b\nc"), ("**|a**", "")
    ])
    func copy(page: String, markdown: String) {
        let editor = EditorPage(page).editor
        #expect(editor.document.markdown(in: editor.selection) == markdown)
    }

    // MARK: VoiceOver

    @Test func blocksAreSpoken() {
        let document = MarkdownDocument(
            "Plan\n# a\n## b\n- c\n3. d\n- [x] **e**\n- [ ] f\n> g\n```\nh\ni\n```\n---\nj", hasTitle: true)
        #expect(SpokenText(document).string == """
            Plan
            Heading, a
            Subheading, b
            Bullet, c
            3. d
            Checkbox, done, e
            Checkbox, not done, f
            Quote, g
            Code, h
            i
            Separator
            j
            """)
    }

    @Test func spokenPlacesAreThoseOfTheText() {
        let document = MarkdownDocument("a\n- [x] **b** c", hasTitle: false)
        let spoken = SpokenText(document)
        #expect(spoken.string == "a\nCheckbox, done, b c")
        for (source, place) in [(0, 0), (1, 1), (8, 18), (10, 18), (11, 19), (14, 20), (15, 21)] {
            #expect(spoken.spoken(source) == place, "\(source)")
        }
        #expect(spoken.source(18) == 10)
        #expect(spoken.source(5) == 2)
        #expect(spoken.source(21) == 15)
    }
}
