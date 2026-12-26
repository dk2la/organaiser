@testable import OrganaiserCore
import Testing

/// How the text of a dictated Note is put together.
struct DictationTextTests {
    private let cleaned = DictationText.Cleaned(title: "Milk", text: "Buy milk.")

    @Test func aLongLineBeginsWithItsFirstClauseAsTheTitle() {
        let text = "Think about the phone, it should show notes and open quickly. And 3.5 more things"
        #expect(DictationText.withTitle(text)
            == "Think about the phone\nIt should show notes and open quickly. And 3.5 more things")
        #expect(DictationText.withTitle("Short, and simple") == "Short, and simple")
        #expect(DictationText.withTitle("Um, " + text).hasPrefix("Um, Think about the phone\n"))  // "Um" says nothing.
        let twoLines = "First line, " + String(repeating: "long ", count: 20) + "\nSecond"
        #expect(DictationText.withTitle(twoLines) == twoLines)
    }

    @Test func aTextWrittenOverThePlaceholderIsKept() {
        let text = DictationText.waiting(after: "", deviceName: "Mac")
        #expect(text == "Dictation\nThe text of this dictation follows. Its audio is on Mac.")
        #expect(DictationText.filled(text, with: "Buy milk") == "Buy milk")
        let mine = DictationText.waiting(after: "Mine", deviceName: "Mac") + "\nMore"
        #expect(DictationText.filled(mine, with: "Buy milk") == "Mine\nBuy milk\nMore")
        #expect(DictationText.filled("Mine", with: "Buy milk") == "Mine\nBuy milk")
    }

    @Test func theCleanedTextFillsThePlaceholderToo() {
        let text = DictationText.waiting(after: "", deviceName: "")
        #expect(DictationText.filled(text, with: "um buy milk", cleaned: cleaned) == "Milk\nBuy milk.")
        let mine = DictationText.waiting(after: "Mine", deviceName: "")
        #expect(DictationText.filled(mine, with: "um buy milk", cleaned: cleaned) == "Mine\nBuy milk.")
    }

    @Test(arguments: [
        ("um buy milk", "Milk\nBuy milk."),
        ("Mine um buy milk", "Mine\nBuy milk."),
        ("Mine\n\num buy milk\nMore", "Mine\n\nBuy milk.\nMore")
    ])
    func onlyTheWordsAreReplaced(text: String, result: String) {
        #expect(DictationText.cleaned(text, of: "um buy milk", to: cleaned) == result)
    }

    @Test(arguments: ["um buy milk!", "um buy milk and bread", "buy milk", "drum buy milk", ""])
    func wordsThatWereChangedAreNotFound(text: String) {
        #expect(DictationText.cleaned(text, of: "um buy milk", to: cleaned) == nil)
        #expect(!DictationText.isAsSaid("um buy milk", in: text))
    }

    @Test func aLongDictationIsFoundWithTheTitleItGot() {
        let words = "Think about the phone, it should show notes and open quickly. And 3.5 more things"
        let text = DictationText.text(words, after: "")
        #expect(text != words)
        #expect(DictationText.cleaned(text, of: words, to: cleaned) == "Milk\nBuy milk.")
    }

    // MARK: The answer of the LLM

    @Test func theAnswerIsReadWithItsTitleOnce() {
        func read(_ arguments: [String: Any]) -> DictationText.Cleaned? {
            CaptureTools.readCleaned([.call("write_down", arguments)])
        }
        #expect(read(["title": "Milk", "text": "Buy milk."]) == cleaned)
        #expect(read(["title": "# Milk\n", "text": "Milk\nBuy milk."]) == cleaned)
        #expect(read(["title": "Buy milk"]) == .init(title: "Buy milk", text: ""))
        #expect(read(["title": "Buy milk", "text": "Buy milk"]) == .init(title: "Buy milk", text: ""))
        #expect(read(["title": "", "text": "Milk\nBuy milk."]) == cleaned)
        #expect(read(["title": " ", "text": ""]) == nil)
        #expect(CaptureTools.readCleaned([.createTask(title: "Buy milk")]) == nil)
        #expect(CaptureTools.readCleaned([LLMToolCall(name: "write_down", arguments: "Buy")]) == nil)
    }

    @Test func aLongDictationMayHaveALongAnswer() {
        let words = String(repeating: "молоко ", count: 1_000)
        #expect(CaptureTools.cleaningRequest(for: words, modelID: "x").maxTokens == 7_000)
        #expect(CaptureTools.cleaningRequest(for: "Buy milk", modelID: "x").maxTokens == 2_000)
    }
}
