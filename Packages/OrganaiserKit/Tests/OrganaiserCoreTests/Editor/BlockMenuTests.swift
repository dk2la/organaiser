@testable import OrganaiserCore
import Testing

struct BlockMenuTests {
    private func page(_ text: String = "|", typing keys: String, hasTitle: Bool = false) -> EditorPage {
        var page = EditorPage(text, hasTitle: hasTitle)
        page.type(keys)
        return page
    }

    private func names(_ page: EditorPage) -> [String] { page.editor.menu?.hits.map(\.name) ?? [] }

    @Test func aSlashInAnEmptyBlockOffersAllBlocks() {
        let page = page(typing: "/")
        #expect(names(page) == [
            "Text", "Heading", "Subheading", "Bullet list", "Numbered list", "Checkbox", "Quote", "Code"
        ])
        #expect(page.editor.menu?.hits.map(\.mark) == ["", "#", "##", "-", "1.", "[]", ">", "```"])
        #expect(page.editor.menu?.index == 0)
    }

    @Test func itIsNotForOtherSlashes() {
        #expect(names(page(typing: "a/")).isEmpty)
        #expect(names(page(typing: "/a b")).isEmpty)
        #expect(names(page(typing: "/", hasTitle: true)).isEmpty)
        #expect(names(page("```\na\n|\n```", typing: "/")).isEmpty)
        #expect(names(page("- |", typing: "/")).count == 8)
    }

    @Test(arguments: [
        ("/head", ["Heading", "Subheading"]), ("/list", ["Bullet list", "Numbered list"]), ("/спис", ["Bullet list"]),
        ("/Заг", ["Heading", "Subheading"]), ("/чек", ["Checkbox"]), ("/код", ["Code"]), ("/xyz", [])
    ])
    func typingFiltersInEnglishAndRussian(keys: String, hits: [String]) {
        #expect(names(page(typing: keys)) == hits)
    }

    @Test(arguments: [
        ("Text", "|"), ("Heading", "# |"), ("Subheading", "## |"), ("Bullet list", "- |"), ("Numbered list", "1. |"),
        ("Checkbox", "- [ ] |"), ("Quote", "> |"), ("Code", "```\n|\n```")
    ])
    func choosing(name: String, result: String) {
        var page = page("a\n|\nb", typing: "/")
        page.choose(name)
        #expect(page.shown == "a\n" + result + "\nb")
        #expect(page.editor.menu == nil)
    }

    @Test func choosingReplacesTheKindOfTheBlock() {
        var page = page("- |", typing: "/")
        page.choose("Heading")
        #expect(page.shown == "# |")
        page = self.page("```\n|\n```", typing: "/")
        page.choose("Quote")
        #expect(page.shown == "> |")
        page = self.page("1. a\n|", typing: "/")
        page.choose("Numbered list")
        #expect(page.shown == "1. a\n2. |")
    }

    @Test func arrowsAndReturn() {
        var page = page(typing: "/")
        page.moveInMenu(by: -1)
        #expect(page.editor.menu?.index == 7)
        page.moveInMenu(by: 1)
        page.moveInMenu(by: 5)
        page.press(.return)
        #expect(page.shown == "- [ ] |")
    }

    @Test func escapeClosesItUntilTheSlashIsGone() {
        var page = page(typing: "/h")
        page.closeMenu()
        #expect(page.editor.menu == nil)
        page.type("e")
        #expect(page.editor.menu == nil)
        page.press(.backspace, .backspace, .backspace)
        page.type("/")
        #expect(names(page).count == 8)
    }

    @Test func itComesBackWhenTheWordFitsAgain() {
        var page = page(typing: "/hex")
        #expect(page.editor.menu == nil)
        page.press(.backspace)
        #expect(names(page) == ["Heading", "Subheading", "Checkbox"])
    }

    @Test func itClosesWhenTheCursorLeavesTheLine() {
        var page = page("a\n|", typing: "/")
        page.move(-3)
        #expect(page.editor.menu == nil)
    }
}
