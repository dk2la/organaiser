@testable import OrganaiserDesign
import Testing

/// What SwiftUI gives the text view while the user types, which can be a text from before the last key.
@MainActor
struct ReportedTextsTests {
    private let page = ShownText()

    private func onTyping(_ type: @escaping @MainActor (String) -> Void) {
        page.view.actions = NoteTextEditor.Actions(
            type: type, begin: {}, end: {}, escape: {}, cursorIsPlaced: {})
    }

    /// As a model is about to change, SwiftUI finishes the updates that are waiting, still with the old text.
    @Test func theTextFromBeforeAKeyDoesNotTakeTheKeyBack() {
        var stored = ""
        onTyping { [page] text in
            page.view.show(stored)
            stored = text
        }
        page.type("Plan\n- line 1\nline 2")
        #expect(page.shown == "Plan\n- line 1\n- line 2|")
        #expect(stored == "Plan\n- line 1\n- line 2")
        page.view.show(stored)
        #expect(page.shown == "Plan\n- line 1\n- line 2|")
    }

    @Test func textsThatComeLateChangeNothing() {
        var typed: [String] = []
        page.show("Plan|")
        onTyping { typed.append($0) }
        page.type("ned")
        for text in ["Plan"] + typed { page.view.show(text) }
        #expect(page.shown == "Planned|")
    }

    /// Someone took the last words back on another device.
    @Test func aTextThatWasTypedBeforeIsShownWhenItComesFromElsewhere() {
        page.show("Plan|")
        onTyping { _ in }
        page.type("ned")
        page.view.show("Planned")
        page.view.show("Plan")
        #expect(page.shown == "Plan|")
    }
}
