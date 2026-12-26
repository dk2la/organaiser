@testable import OrganaiserCore
import Testing

/// What VoiceOver reads on the iPhone, where every block is an element of its own.
struct SpokenBlocksTests {
    @Test func everyBlockSaysWhatItIs() {
        let text = """
            Plan
            ## When

            - [x] done **now**
            > said
            1. one
            ---
            """
        let blocks = SpokenText.blocks(of: MarkdownDocument(text, hasTitle: true))
        #expect(blocks.map(\.text) == [
            "Plan", "Subheading, When", "Checkbox, done, done now", "Quote, said", "1. one", "Separator"
        ])
        #expect(blocks.map(\.lines.lowerBound) == [0, 1, 3, 4, 5, 6])
        #expect(blocks[2].kind == .checkbox(isDone: true))
    }

    @Test func codeIsOneBlockWithoutItsBackticks() {
        let document = MarkdownDocument("a\n```swift\nlet a = 1\nlet b = 2\n```\nb", hasTitle: false)
        let blocks = SpokenText.blocks(of: document)
        #expect(blocks.map(\.lines) == [0...0, 1...4, 5...5])
        let code = blocks[1].text
        #expect(code.hasPrefix("Code, ") && code.contains("let a = 1\nlet b = 2") && !code.contains("`"), "\(code)")
    }

    @Test func aBlockKnowsItsLinks() {
        let document = MarkdownDocument("see [the **plan**](https://a.b/c) and `x`", hasTitle: false)
        let block = SpokenText.blocks(of: document).first
        #expect(block?.text == "see the plan and x")
        #expect(block?.links == [SpokenText.Link(name: "the plan", address: "https://a.b/c")])
    }
}
