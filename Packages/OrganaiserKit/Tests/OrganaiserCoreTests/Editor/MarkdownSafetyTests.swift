import Foundation
@testable import OrganaiserCore
import Testing

/// The text is the user's data: reading changes nothing, and a key changes only what it is about. Thousands of made-up
/// texts and keys, always the same ones.
struct MarkdownSafetyTests {
    /// Many kinds of Markdown, also what the editor does not know and what is not finished.
    static let samples = [
        "", "\n", "\n\n\n", " ", "a", "a\n", "\r\n", "a\r\nb\r\n\r\nc", "a\rb\r", "a\n\r\nb\n\rc",
        "a\u{2029}b\u{2028}c\u{85}d",
        "# Heading\n\nText with **bold**, *italic*, `code`, [a link](https://a.com \"title\") and <https://a.b>.\n",
        "- a\n  - b\n    - c\n\t- d\n+ e\n* f\n\n1. a\n2) b\n10. c\n   - d",
        "- [ ] a\n- [x] b\n- [X] c\n* [ ] d\n1. [x] e\n- [-] f\n- []",
        "| a | b |\n|---|:-:|\n| 1 | **2** |\n",
        "<details>\n<summary>*a*</summary>\n\n**b**\n\n</details>\n<!-- c -->",
        "```swift\nlet a = \"**b**\"\n\n```\n~~~\n```\n~~~\n````\n```\n````\n", "```\nnot closed\n- a\n**b**",
        "- a\n  ```\n  b\n    c\n  ```\n  d",
        "> a\n> > b\n>\n> - [ ] c\n>d\n> ```\n> e\n> ```\nf",
        "---\ntitle: a\n---\n\n***\n___\n----------\n- - -\n===",
        "Title\n=====\n\nSubtitle\n---\n    indented code\n\ttab",
        "Привет, **мир**! *Как* дела?\n- [ ] Купить молоко\n25. декабря\n> «Цитата»",
        "👩‍👩‍👧‍👦 **😀** e\u{301} 🇷🇺\n- 😀\n# 👍🏽", "\\*not italic\\* \\# \\\\ \\", "**a *b** c* ***d*** ____e____ **f*",
        "[^1]: note\n[a]: https://b.c\n![i](j_k_l)\n[[wiki]]",
        "   \n  # a  \n\t\n - b \n", "a  \nb\\\nc", "*\n-\n+\n1.\n#\n>\n```", "- \n- [ ] \n1. \n# \n> \n",
        "x\u{0}y\u{7F}\u{FEFF}z\u{200B}",
        "$$\na_b*c\n$$\n:::note\n==a==\n~a~ ~~b~~ H~2~O"
    ]

    private struct Random: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return (state ^ (state >> 29)) &* 0xBF58_476D_1CE4_E5B9
        }
    }

    private static let pieces = [
        "a", " ", "\n", "\r\n", "**", "*", "`", "```", "\n```\n", "- ", "- [ ] ", "- [x] ", "1. ", "# ", "> ", "  ",
        "\t", "[a](b)", "[", "](c)", "_",
        "~~", "😀", "я", "\\", "---", "\n\n", "word", "/", "|", "<b>", "https://a.b"
    ]

    private static func text(_ random: inout Random) -> String {
        (0..<Int.random(in: 0...25, using: &random)).map { _ in pieces.randomElement(using: &random) ?? "" }.joined()
    }

    @Test(arguments: samples)
    func readingKeepsEveryCharacter(text: String) {
        for hasTitle in [true, false] {
            let document = MarkdownDocument(text, hasTitle: hasTitle)
            #expect(Array(document.text.utf8) == Array(text.utf8))
            expectWhole(document)
        }
    }

    /// The lines cover the text, and what is hidden in them is in order and inside.
    private func expectWhole(_ document: MarkdownDocument) {
        var place = 0
        for index in document.lines.indices {
            let line = document.lines[index]
            #expect(line.start == place)
            place = line.next
            var end = line.start
            for hidden in document.hiddenRanges(in: index) {
                #expect(hidden.lowerBound >= end && hidden.upperBound <= line.end && !hidden.isEmpty)
                end = hidden.upperBound
            }
        }
        #expect(place == document.units.count)
        #expect(document.lines.last?.breakLength == 0)
    }

    @Test(arguments: 0..<8)
    func readingAPartAgainGivesTheSameAsReadingAll(part: Int) {
        var random = Random(state: UInt64(part + 1))
        for _ in 0..<400 {
            var document = MarkdownDocument(Self.text(&random), hasTitle: Bool.random(using: &random))
            for _ in 0..<6 {
                let ends = [Int.random(in: 0...document.units.count, using: &random),
                            Int.random(in: 0...document.units.count, using: &random)].sorted()
                let new = Bool.random(using: &random) ? Self.pieces.randomElement(using: &random) ?? "" : ""
                let before = document
                let changed = document.replace(ends[0]..<ends[1], with: Array(new.utf16))
                let fresh = MarkdownDocument(document.text, hasTitle: document.hasTitle)
                guard document.units == fresh.units else { break }  // Half an emoji was left.
                let message = "\(before.text.debugDescription) \(ends) \(new.debugDescription)"
                #expect(document.lines == fresh.lines, "\(message)")
                // Only these lines look different.
                let below = document.lines.count - changed.upperBound
                let (old, now) = (before.lines.map(\.kind), document.lines.map(\.kind))
                #expect(old.prefix(changed.lowerBound) == now.prefix(changed.lowerBound))
                #expect(old.suffix(below) == now.suffix(below))
            }
        }
    }

    private static let keys: [EditorKey] = [
        .text("a"), .text(" "), .text("`"), .text("*"), .text("]"), .text("-"), .text("/"), .return, .lineBreak,
        .backspace,
        .forwardDelete, .clear, .tab, .backTab, .bold, .italic, .link("https://x.y"), .link(""), .tick,
        .paste("p\n- q"),
        .paste("```\nr")
    ] + BlockMenu.entries.map(EditorKey.block)

    @Test(arguments: 0..<8)
    func aKeyChangesNothingFarFromTheCursor(part: Int) {
        var random = Random(state: UInt64(part + 100))
        for _ in 0..<250 {
            // Paragraphs apart from what is edited, with everything that must stay in them.
            let before = Self.samples.randomElement(using: &random) ?? ""
            let after = Self.samples.randomElement(using: &random) ?? ""
            // What four keys can reach is not looked at.
            let (above, below) = ("Title\n" + before + "\n\nx", "x\n\n" + after)
            guard MarkdownDocument(above, hasTitle: true).lines.last?.state.fence == nil else { continue }
            let (head, tail) = (above + "\n\ny\n\n", "\n\ny\n\n" + below)
            let middle = Self.text(&random)
            let selectable = MarkdownDocument(head + middle, hasTitle: true)
            guard selectable.lines.last?.state.fence == nil else { continue }
            var editor = MarkdownEditor(head + middle + tail, hasTitle: true)
            let (start, end) = (head.utf16.count, head.utf16.count + middle.utf16.count)
            let ends = [Int.random(in: start...end, using: &random),
                        Int.random(in: start...end, using: &random)].sorted()
            let isCursor = Bool.random(using: &random)
            let low = editor.document.settled(ends[0])
            editor.select(low..<(isCursor ? low : max(low, editor.document.settled(ends[1]))))
            for _ in 0..<4 {
                let key = Self.keys.randomElement(using: &random) ?? .return
                let text = editor.document.text
                // A block of code that is not closed takes in the rest, as in every other app.
                let tail = editor.document.line(at: editor.document.units.count - below.utf16.count)
                guard editor.document.lines[tail].state.fence == nil else { break }
                guard let edit = editor.edit(for: key) else { continue }
                editor.replace(edit.range, with: Array(edit.text.utf16))
                editor.select(edit.selection)
                editor.finish(edit)
                let new = editor.document.text
                let message = "\(text.debugDescription) \(key) \(edit)"
                #expect(new.utf8.starts(with: above.utf8), "\(message)")
                #expect(Array(new.utf8.suffix(below.utf8.count)) == Array(below.utf8), "\(message)")
                #expect(edit.selection.upperBound <= editor.document.units.count, "\(message)")
                #expect(editor.document.lines == MarkdownDocument(new, hasTitle: true).lines, "\(message)")
            }
        }
    }

    @Test(arguments: 0..<4)
    func movingReachesBothEnds(part: Int) {
        var random = Random(state: UInt64(part + 200))
        for _ in 0..<300 {
            let document = MarkdownDocument(Self.text(&random), hasTitle: false)
            var place = document.settled(0)
            var steps = 0
            while case let next = document.place(after: place), next != place {
                #expect(next > place, "\(document.text.debugDescription) \(place)")
                guard next > place else { break }
                (place, steps) = (next, steps + 1)
            }
            #expect(!document.showsAnything(in: place..<document.units.count), "\(document.text.debugDescription)")
            while case let next = document.place(before: place), next != place {
                #expect(next < place, "\(document.text.debugDescription) \(place)")
                guard next < place else { break }
                place = next
            }
            #expect(!document.showsAnything(in: 0..<place), "\(document.text.debugDescription) \(place)")
        }
    }

    @Test(arguments: samples)
    func spokenPlacesStayInTheText(text: String) {
        let document = MarkdownDocument(text, hasTitle: true)
        let spoken = SpokenText(document)
        for place in 0...document.units.count {
            #expect((0...spoken.string.utf16.count).contains(spoken.spoken(place)))
        }
        for place in 0...spoken.string.utf16.count {
            #expect((0...document.units.count).contains(spoken.source(place)))
        }
        // Block by block nothing is left out or said twice.
        let blocks = SpokenText.blocks(of: document)
        #expect(zip(blocks, blocks.dropFirst()).allSatisfy { $0.lines.upperBound < $1.lines.lowerBound })
        let inBlocks = Set(blocks.flatMap(\.lines))
        for index in document.lines.indices where !inBlocks.contains(index) {
            #expect(!document.showsAnything(in: document.lines[index].range))
        }
    }
}
