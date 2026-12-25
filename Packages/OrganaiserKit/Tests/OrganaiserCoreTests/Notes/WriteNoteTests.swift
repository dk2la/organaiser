import Foundation
import OrganaiserCore
import Testing

/// Writing a Note as one text whose first line is the title, saved many times but logged once.
struct WriteNoteTests {
    private let commands = makeCommandLayer()
    private let id = UUID()

    @discardableResult
    private func write(_ text: String, stretch: UUID) async throws -> WrittenNote {
        try await commands.execute(WriteNote(note: id, text: text, stretch: stretch), as: .user)
    }

    private func log() async throws -> [ActivityEntry] {
        try await commands.execute(ListActivityLog(), as: .user)
    }

    private func stored() async throws -> Note {
        try await commands.execute(GetNote(note: id), as: .user).note
    }

    @Test func theFirstLineIsTheTitleAndTheRestTheBody() async throws {
        try await write("Plan\nShip it\n\nThen rest", stretch: UUID())

        #expect(try await stored().title == "Plan")
        #expect(try await stored().body == "Ship it\n\nThen rest")
    }

    @Test func withoutAFirstLineTheTitleComesFromTheFirstWords() async throws {
        let text = "\n- [ ] **Call** the electrician about the lamp in the hall and ask for a price\nMore"
        try await write(text, stretch: UUID())

        #expect(try await stored().title == "Call the electrician about the lamp in the hall")
        #expect(NoteText.text(of: try await stored()) == text)
    }

    @Test(arguments: ["Plan", "Plan\nBody", "Plan\n\nBody\n", "\nOnly a body", "\n\n# Heading\ntext", "\n---",
                      "Roadmap\n# Roadmap\ntext", "Roadmap\n\n# Roadmap"])
    func aNoteOpensWithTheTextThatWasWritten(text: String) async throws {
        try await write(text, stretch: UUID())

        #expect(NoteText.text(of: try await stored()) == text)
    }

    @Test func oneStretchOfWritingIsOneEntryAndIsUndoneAsOne() async throws {
        let before = UUID()
        try await write("Plan\nold", stretch: before)
        let old = try await stored()
        let stretch = UUID()
        for text in ["Plan\nn", "Plan\nne", "Roadmap\nnew"] { try await write(text, stretch: stretch) }

        let entries = try await log()
        #expect(entries.map(\.summary) == ["Changed Note “Roadmap”", "Created Note “Plan”"])
        try await commands.execute(UndoChange(entryID: try #require(entries.first).id), as: .user)
        #expect(try await stored() == old)
    }

    @Test func aNewNoteWrittenInOneStretchIsUndoneAsOne() async throws {
        let stretch = UUID()
        for text in ["P", "Plan", "Plan\nnew"] { try await write(text, stretch: stretch) }

        let entries = try await log()
        #expect(entries.map(\.summary) == ["Created Note “Plan”"])
        try await commands.execute(UndoChange(entryID: try #require(entries.first).id), as: .user)
        #expect(try await commands.execute(ListNotes(), as: .user).isEmpty)
    }

    @Test func aChangeByAnAgentInBetweenStaysAnEntryOfItsOwn() async throws {
        let stretch = UUID()
        try await write("Plan\nmine", stretch: stretch)
        _ = try await commands.execute(EditNote(note: id, body: "theirs"), as: .agent(name: "Claude"))
        let theirs = try await stored()

        let written = try await write("Plan\nmine again", stretch: stretch)
        try await write("Plan\nmine once more", stretch: written.stretch)

        #expect(try await log().count == 3)
        try await commands.execute(UndoChange(entryID: written.stretch), as: .user)
        #expect(try await stored() == theirs)
    }

    @Test func aNewNoteThatIsEmptiedLeavesNothingBehind() async throws {
        let stretch = UUID()
        try await write("Plan", stretch: stretch)
        try await write(" \n ", stretch: stretch)

        #expect(try await commands.execute(ListNotes(), as: .user).isEmpty)
        #expect(try await commands.execute(ListTrash(), as: .user).isEmpty)
        #expect(try await log().isEmpty)
    }

    @Test func anOldNoteThatIsEmptiedIsGoneButCanBeBroughtBack() async throws {
        try await write("Plan\ntext", stretch: UUID())
        let old = try await stored()
        try await write("", stretch: UUID())

        #expect(try await commands.execute(ListNotes(), as: .user).isEmpty)
        #expect(try await commands.execute(ListTrash(), as: .user).isEmpty)
        try await commands.execute(UndoChange(entryID: try #require(try await log().first).id), as: .user)
        #expect(try await stored() == old)
    }

    @Test func writingBackWhatWasThereLeavesNoEntry() async throws {
        try await write("Plan\ntext", stretch: UUID())
        let old = try await stored()
        let stretch = UUID()
        try await write("Plan\ntext and more", stretch: stretch)
        try await write("Plan\ntext", stretch: stretch)

        #expect(try await log().count == 1)
        #expect(try await stored() == old)
    }

    @Test func writingOnBringsANoteBackFromTrash() async throws {
        let stretch = UUID()
        try await write("Plan", stretch: stretch)
        _ = try await commands.execute(DeleteNote(note: id), as: .agent(name: "Claude"))
        try await write("Plan\nmore", stretch: stretch)

        #expect(try await stored().body == "more")
        #expect(try await commands.execute(ListTrash(), as: .user).isEmpty)
    }

    @Test func aNoteEmptiedAndFilledAgainInOneStretchIsStillTheSame() async throws {
        try await write("Plan", stretch: UUID())
        let old = try await stored()
        let stretch = UUID()
        try await write("", stretch: stretch)
        try await write("Roadmap", stretch: stretch)

        #expect(try await stored().createdAt == old.createdAt)
        #expect(try await log().map(\.summary) == ["Changed Note “Roadmap”", "Created Note “Plan”"])
    }

    @Test func theEntryOfAStretchIsStoredOnce() async throws {
        let store = InMemoryTrackerStore()
        let commands = makeCommandLayer(store: store)
        let stretch = UUID()
        for text in ["Plan", "Plan\nmore"] {
            _ = try await commands.execute(WriteNote(note: id, text: text, stretch: stretch), as: .user)
        }

        let restarted = makeCommandLayer(store: store)
        #expect(try await restarted.execute(ListActivityLog(), as: .user).map(\.summary) == ["Created Note “Plan”"])
    }
}
