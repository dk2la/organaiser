@testable import OrganaiserCore
import Testing

/// How the text of a dictated Note is put together.
struct DictationTextTests {
    @Test func aLongLineBeginsWithItsFirstClauseAsTheTitle() {
        let text = "Think about the phone, it should show notes and open quickly. And 3.5 more things"
        #expect(DictationText.withTitle(text)
            == "Think about the phone\nIt should show notes and open quickly. And 3.5 more things")
        #expect(DictationText.withTitle("Short, and simple") == "Short, and simple")
        let twoLines = "First line, " + String(repeating: "long ", count: 20) + "\nSecond"
        #expect(DictationText.withTitle(twoLines) == twoLines)
    }

    @Test func aTextWrittenOverThePlaceholderIsKept() {
        let text = DictationText.placeholder(deviceName: "Mac")
        #expect(DictationText.filled(text, with: "Buy milk") == "Buy milk")
        #expect(DictationText.filled("Mine\n\(text)\nMore", with: "Buy milk") == "Mine\nBuy milk\nMore")
        #expect(DictationText.filled("Mine", with: "Buy milk") == "Mine\nBuy milk")
    }
}
