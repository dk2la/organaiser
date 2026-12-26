import Foundation
@testable import OrganaiserCore
import Testing

/// The card in the corner: only what the user has not seen, and several results on one card.
extension DictationPanelModelTests {
    private var late: LateResultsModel { panel.late }

    /// Dictates something and closes the panel at once; what is found in it are these Tasks.
    private func closeEarly(_ words: String, finding titles: String...) async {
        await bed.llm.clean(with: .success([.writeDown(words)]))
        await bed.llm.reply(with: titles.map { .createTask(title: $0) })
        await speak(.hearing(words))
        panel.close()
        await panel.settleAll()
    }

    @Test func aResultThatComesAfterThePanelWasClosedShowsOnACard() async throws {
        await closeEarly("Milk", finding: "Buy milk", "Buy bread")
        try await eventually { late.pages.count == 1 }
        #expect(late.pages.first?.text == "Milk")
        #expect(late.countLeft == 2 && !late.isAllAdded && panel.stage == nil)
    }

    @Test func closingWhileAIWorksShowsItLaterToo() async throws {
        await bed.llm.clean(with: .success([.writeDown("Milk")]))
        await bed.llm.reply(with: [.createTask(title: "Buy milk")])
        await speak(.hearing("Milk"))
        panel.toggle()
        #expect(panel.stage == .saving && panel.press(.us(.escape)))
        #expect(panel.stage == nil)
        await panel.settleAll()
        try await eventually { late.pages.count == 1 }
        #expect(panel.stage == nil && panel.page == nil)
    }

    @Test func anotherDictationDoesNotLoseTheResultOfTheLast() async throws {
        await bed.llm.clean(with: .success([.writeDown("Milk")]))
        await bed.llm.reply(with: [.createTask(title: "Buy milk")])
        await speak(.hearing("Milk"))
        panel.toggle()
        #expect(panel.stage == .saving)
        panel.toggle()
        #expect(panel.stage == .listening)
        await panel.settle()
        try await eventually { late.pages.count == 1 }
        #expect(panel.isListening)
    }

    @Test func aNoteTheUserLooksAtNeedsNoCard() async throws {
        late.isSeen = { _ in true }
        await closeEarly("Milk", finding: "Buy milk")
        await late.look()
        #expect(late.pages.isEmpty)
    }

    @Test func itemsAreAddedOnTheCard() async throws {
        await closeEarly("Milk", finding: "Buy milk", "Buy bread", "Buy eggs")
        try await eventually { late.pages.count == 1 }
        let page = try #require(late.pages.first)
        late.add(page.found.rows[1].id, in: page)
        await late.settle()
        #expect(try await bed.taskTitles() == ["Buy bread"])
        #expect(late.countLeft == 2)
        late.addAll()
        await late.settle()
        #expect(try await bed.taskTitles().count == 3)
        #expect(late.isAllAdded)
        late.close()
        #expect(late.pages.isEmpty)
    }

    @Test func theNoteOfACardOpensInTheMainWindow() async throws {
        await closeEarly("Milk", finding: "Buy milk")
        try await eventually { late.pages.count == 1 }
        let page = try #require(late.pages.first)
        panel.open(page)
        #expect(actions.navigator.takeShownNote() == page.noteID)
        #expect(late.pages.isEmpty)
    }

    @Test func aNoteThatIsDeletedLeavesTheCard() async throws {
        await closeEarly("Milk", finding: "Buy milk")
        try await eventually { late.pages.count == 1 }
        let id = try #require(late.pages.first?.noteID)
        _ = try await bed.commands.execute(DeleteNote(note: id), as: .user)
        try await eventually { late.pages.isEmpty }
    }

    // MARK: Without a network

    @Test func withoutANetworkThePanelSaysSoAndTheResultsShareACard() async throws {
        for _ in 0..<2 {
            await speak(.offline)
            try await eventually { panel.isOffline }
            panel.toggle()
            await panel.settle()
            #expect(panel.stage == .offline && panel.isDone)
            panel.close()
        }
        #expect(try await notes().count == 2)
        #expect(late.pages.isEmpty)
        await bed.service.processQueue()
        await late.look()
        #expect(late.pages.isEmpty)  // Still offline.

        bed.transcriber.use(.hearing("Buy milk"))
        await bed.llm.reply(with: [.createTask(title: "Buy milk")])
        await bed.llm.reply(with: [.createTask(title: "Buy milk again")])
        await bed.service.processQueue()
        try await eventually { late.pages.count == 2 }
        #expect(late.pages.allSatisfy { $0.text == "Buy milk" })
        #expect(late.countLeft == 2)
    }
}
