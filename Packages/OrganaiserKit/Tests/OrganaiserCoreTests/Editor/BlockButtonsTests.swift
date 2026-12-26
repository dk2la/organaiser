@testable import OrganaiserCore
import Testing

/// The buttons above the iPhone's keyboard: they change blocks that are written already.
struct BlockButtonsTests {
    private func entry(_ name: String) throws -> BlockMenu.Entry {
        try #require(BlockMenu.entries.first { $0.name == name })
    }

    private func result(of name: String, in text: String, hasTitle: Bool = false) throws -> String {
        var page = EditorPage(text, hasTitle: hasTitle)
        page.press(.block(try entry(name)))
        return page.shown
    }

    @Test(arguments: [
        ("Text", "- a **b|**"), ("Heading", "# a **b|**"), ("Subheading", "## a **b|**"),
        ("Numbered list", "1. a **b|**"), ("Checkbox", "- [ ] a **b|**"), ("Quote", "> a **b|**"),
        ("Code", "```\na **b|**\n```")
    ])
    func aLineKeepsItsTextAndTheCursor(name: String, result: String) throws {
        // A line of text cannot become text; it is a bullet there.
        let start = name == "Text" ? "a **b|**" : "- a **b|**"
        let expected = "x\n" + (name == "Text" ? "a **b|**" : result) + "\ny"
        #expect(try self.result(of: name, in: "x\n" + start + "\ny") == expected)
    }

    @Test(arguments: [
        ("Heading", "# a|b"), ("Subheading", "### a|b"), ("Bullet list", "* a|b"), ("Numbered list", "1) a|b"),
        ("Checkbox", "- [x] a|b"), ("Quote", "> a|b"), ("Code", "```\na|b\n```")
    ])
    func theSameAgainMakesItText(name: String, start: String) throws {
        #expect(try result(of: name, in: "x\n" + start + "\ny") == "x\na|b\ny")
    }

    @Test func severalLinesBecomeItems() throws {
        #expect(try result(of: "Numbered list", in: "x\n‹a\n\n- b\n> c›\ny") == "x\n1. ‹a\n\n2. b\n3. c›\ny")
        #expect(try result(of: "Numbered list", in: "4) x\n‹a\nb›") == "4) x\n5) ‹a\n6) b›")
        // What is one already stays as it is, with its tick.
        #expect(try result(of: "Checkbox", in: "‹a\n- [x] b\n  - c›") == "- [ ] ‹a\n- [x] b\n  - [ ] c›")
        #expect(try result(of: "Code", in: "‹# a\n- b›") == "```\n‹a\nb›\n```")
    }

    @Test func codeIsTakenOutOfItsBackticksAsAWhole() throws {
        #expect(try result(of: "Code", in: "x\n```swift\na\n|b\n```\ny") == "x\na\n|b\ny")
        #expect(try result(of: "Quote", in: "```\na\nb|\n```") == "> a\n> b|")
        #expect(try result(of: "Heading", in: "```\n|\n```\ny") == "# |\ny")
        #expect(try result(of: "Code", in: "```|\n```\ny") == "|\ny")
        #expect(try result(of: "Code", in: "‹a\n```\nb›\n```") == "```\n‹a\nb›\n```")
    }

    @Test func backticksInTheTextStayCode() throws {
        #expect(try result(of: "Code", in: "- ```x|") == "````\n```x|\n````")
    }

    @Test func anEmptyLineBecomesABlockToWriteIn() throws {
        #expect(try result(of: "Checkbox", in: "a\n|") == "a\n- [ ] |")
        #expect(try result(of: "Code", in: "a\n|\nb") == "a\n```\n|\n```\nb")
        #expect(try result(of: "Checkbox", in: "a\r\n|\r\nb") == "a\r\n- [ ] |\r\nb")
    }

    @Test func theTitleIsNoBlock() throws {
        #expect(try result(of: "Heading", in: "a|\nb", hasTitle: true) == "a|\nb")
        #expect(try result(of: "Heading", in: "a‹b\nc›d", hasTitle: true) == "a‹b\n# c›d")
        #expect(try result(of: "Heading", in: "a\n---|\nb") == "a\n---|\nb")
    }

    // MARK: The menu without a slash

    @Test func theMenuOpensForAWrittenBlock() throws {
        var page = EditorPage("a\n## b|")
        page.editor.openBlocks()
        #expect(page.editor.menu?.hits.count == 8)
        #expect(page.editor.menu?.index == 2)
        page.choose("Checkbox")
        #expect(page.shown == "a\n- [ ] b|")
        #expect(page.editor.menu == nil)

        page.editor.openBlocks()
        page.press(.return)
        #expect(page.shown == "a\n- [ ] b|")
        #expect(page.editor.menu == nil)

        page.editor.openBlocks()
        page.type("c")
        #expect(page.shown == "a\n- [ ] bc|")
        #expect(page.editor.menu == nil)
    }

    @Test func theMenuAfterASlashReplacesIt() throws {
        var page = EditorPage("a\n/|")
        page.editor.openBlocks()
        page.choose("Quote")
        #expect(page.shown == "a\n> |")
    }

    @Test func thereAreNoBlocksForTheTitle() {
        var page = EditorPage("a|\nb", hasTitle: true)
        page.editor.openBlocks()
        #expect(page.editor.menu == nil)
        #expect(page.editor.state == MarkdownEditor.State())
    }

    // MARK: What the buttons show

    @Test func theyShowWhatIsAtTheCursor() {
        func state(_ text: String) -> MarkdownEditor.State { EditorPage(text).editor.state }
        #expect(state("- [x] a|").block?.name == "Checkbox")
        #expect(state("> a|").block?.name == "Quote")
        #expect(state("#### a|").block?.name == "Subheading")
        #expect(state("```\na|\n```").block?.name == "Code")
        #expect(state("```\na|\n```").canFormat == false)
        #expect(state("a **b|** c").isBold)
        #expect(!state("a **b** c|").isBold)
        #expect(state("‹a› **b**").isBold == false)
        #expect(state("***‹a›***").isItalic)
        #expect(state("[a|b](https://c.d)").isLink)
    }

    @Test func theyShowWhatIsTypedNext() {
        var page = EditorPage("a |")
        page.press(.bold)
        #expect(page.editor.state.isBold)
        page.press(.bold)
        #expect(!page.editor.state.isBold)
    }
}
