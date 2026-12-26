@testable import OrganaiserCore
import Testing

/// What the editor makes of a text in Markdown.
struct MarkdownReadingTests {
    private func described(_ text: String, hasTitle: Bool = false) -> [String] {
        MarkdownDocument(text, hasTitle: hasTitle).described
    }

    private func formats(_ text: String) -> [String] { MarkdownDocument(text, hasTitle: false).formats(in: 0) }

    @Test func theNoteOfThePrototype() {
        #expect(described("""
            How notes should feel
            Open the page and write.
            ## What annoys me
            - [x] Six steps
            - [ ] Losing the cursor
            > The first line is the title.
            Try `#` here
            """, hasTitle: true) == [
                "title: How notes should feel", "text: Open the page and write.", "h2: What annoys me",
                "[x]: Six steps",
                "[ ]: Losing the cursor", ">text: The first line is the title.", "text: Try # here"
            ])
    }

    @Test func theTitleIsPlainText() {
        #expect(described("# **Plan**\n# Plan", hasTitle: true) == ["title: # **Plan**", "h1: Plan"])
    }

    @Test(arguments: [
        ("# a", "h1: a"), ("###### a", "h6: a"), ("####### a", "text: ####### a"), ("#a", "text: #a"),
        ("#", "text: #"),
        ("# ", "h1: "), ("- a", "•: a"), ("* a", "•: a"), ("+ a", "•: a"), ("-a", "text: -a"), ("-", "text: -"),
        ("1. a", "1.: a"), ("1) a", "1): a"), ("1.a", "text: 1.a"), ("7. a", "7.: a"), ("- [ ] a", "[ ]: a"),
        ("- [x] a", "[x]: a"), ("- [X] a", "[x]: a"), ("- [ ]", "[ ]: "), ("- []", "•: []"), ("- [ ]a", "•: [ ]a"),
        ("[ ] a", "text: [ ] a"), ("> a", ">text: a"), (">a", "text: >a"), (">", "text: >"), ("> > a", ">>text: a"),
        ("> - [x] a", ">[x]: a"), ("---", "rule: "), ("***", "rule: "), ("--", "text: --"),
        ("| a | b |", "text: | a | b |"),
        ("<div>", "text: <div>"), ("    a", "text:     a"), ("", "text: ")
    ])
    func oneLine(text: String, result: String) {
        #expect(described(text) == [result])
    }

    @Test func numberedItemsAreCounted() {
        #expect(described("1. a\n1. b\n5. c\n\n1. d\n1) e\n- f\n3. g") == [
            "1.: a", "2.: b", "3.: c", "text: ", "1.: d", "1): e", "•: f", "3.: g"
        ])
    }

    @Test func aDateInTheTextIsNoList() {
        #expect(described("Party\n25. December") == ["text: Party", "text: 25. December"])
        #expect(described("1. a\nmore\n2. b") == ["1.: a", "text: more", "2.: b"])
    }

    @Test func nestedLists() {
        #expect(described("- a\n  - b\n    - [x] c\n      more\n  - d\n- e\n\t1. f\n\t2. g\n3. h") == [
            "•: a", "→•: b", "→→[x]: c", "→→→text: more", "→•: d", "•: e", "→1.: f", "→2.: g", "3.: h"
        ])
        #expect(described("1. a\n   - b\n\n   more\n2. c") == ["1.: a", "→•: b", "text: ", "→text: more", "2.: c"])
    }

    @Test func blocksOfCode() {
        #expect(described("```swift\n# a\n\n**b**\n```\n# c") == ["code: # a", "code: ", "code: **b**", "h1: c"])
        #expect(described("```\n```\na") == ["empty code: ", "text: a"])
        #expect(described("a\n~~~\nb\n```\n~~~") == ["text: a", "code: b", "code: ```"])
        #expect(described("````\n```\n````\na") == ["code: ```", "text: a"])
        // Not closed: to the end.
        #expect(described("```\na\n# b") == ["code: a", "code: # b"])
        #expect(described("- a\n  ```\n    b\n  c\n  ```\n- d") == ["•: a", "→code:   b", "→code: c", "•: d"])
        #expect(described("> ```\n> a\nb") == [">code: a", "text: b"])
    }

    @Test(arguments: [
        ("**a** b", ["bold: a"]), ("__a__", ["bold: a"]), ("*a*", ["italic: a"]), ("_a_", ["italic: a"]),
        ("***a***", ["italic: a", "bold: a"]), ("**a *b* c**", ["bold: a b c", "italic: b"]),
        ("~~a~~", ["strikethrough: a"]),
        ("`a **b**`", ["code: a **b**"]), ("`` a`b ``", ["code: a`b"]), ("`a", []), ("2 * 3 * 4", []), ("2*3*4", []),
        ("snake_case_name", []), ("** a **", []), ("**a", []), ("****", []), (#"\*a\*"#, ["escape: *", "escape: *"]),
        ("**Важно:**текст", ["bold: Важно:"]), ("**б**ольшой", ["bold: б"]), ("*.txt and *.md", []),
        ("f(*args, **kw)", []),
        ("😀**a**😀", ["bold: a"]), ("<b title=\"*a*\">", []), ("**a**b**c**", ["bold: a", "bold: c"])
    ])
    func formatsWithinALine(text: String, result: [String]) {
        #expect(formats(text) == result)
    }

    @Test(arguments: [
        ("[a](https://b.c)", ["link(\"https://b.c\"): a"]), ("[a](<b c> \"d\")", ["link(\"b c\"): a"]),
        ("[a](b(c)d)", ["link(\"b(c)d\"): a"]), ("[**a** b](c)", ["link(\"c\"): a b", "bold: a"]), ("[a] (b)", []),
        ("[a]", []), ("[](b)", []), ("![a](b)", []), ("![*a*](b) *c*", ["italic: c"]),
        ("<https://a.b>", ["link(\"https://a.b\"): https://a.b"]), ("<a@b.c>", ["link(\"mailto:a@b.c\"): a@b.c"]),
        ("see https://a.b/c_d_e.", ["link(\"https://a.b/c_d_e\"): https://a.b/c_d_e"]),
        ("(https://a.b/(c))", ["link(\"https://a.b/(c)\"): https://a.b/(c)"]), ("https://", []), ("xhttps://a.b", [])
    ])
    func links(text: String, result: [String]) {
        #expect(formats(text) == result)
    }
}
