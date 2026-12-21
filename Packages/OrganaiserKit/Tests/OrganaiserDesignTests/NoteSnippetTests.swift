import OrganaiserDesign
import Testing

/// The one-line preview of a Note's text in the Note list (prototype `.nli .s`): the Markdown marks are
/// dropped and lines run together.
struct NoteSnippetTests {
    @Test func dropsHeadingListAndEmphasisMarksAndJoinsLines() {
        let body = "# MVP feature ideas\n\n- Proposal review sheet\n- **Morning** notification\n\nKeep it simple."

        let expected = "MVP feature ideas Proposal review sheet Morning notification Keep it simple."

        #expect(NoteSnippet.text(of: body) == expected)
    }

    @Test func dropsQuoteCodeAndTaskListMarks() {
        let body = "> A quote\n- [ ] Open item\n- [x] Done item\n```\nlet x = 1\n```\nUse `code` here"

        #expect(NoteSnippet.text(of: body) == "A quote Open item Done item let x = 1 Use code here")
    }

    @Test func keepsHyphensAndNumbersInsideText() {
        #expect(NoteSnippet.text(of: "1. Call ORG-12 owner\n2. Re-plan Q1") == "Call ORG-12 owner Re-plan Q1")
    }

    @Test(arguments: ["", "  \n\n ", "#\n---\n"])
    func emptyOrMarkOnlyTextHasNoSnippet(body: String) {
        #expect(NoteSnippet.text(of: body).isEmpty)
    }

    @Test func longTextIsCutAtTheLimitWithoutATrailingSpace() {
        let snippet = NoteSnippet.text(of: "one two three four", maxLength: 8)

        #expect(snippet == "one two")
    }
}
