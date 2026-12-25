import Foundation
@testable import OrganaiserCore
import Testing

/// Opening a Note and writing, driven the way the Notes screen drives it.
@MainActor
struct NoteWritingTests {
    private let store = InMemoryTrackerStore()
    private let commands: CommandLayer
    private let notes: NoteListModel

    init() {
        commands = makeCommandLayer(store: store)
        notes = NoteListModel(commands: commands, keepsNoteOpen: true, pause: .seconds(600))
    }

    private func titles() async throws -> [String] {
        try await commands.execute(ListNotes(), as: .user).map(\.title)
    }

    private func log() async throws -> [String] {
        try await commands.execute(ListActivityLog(), as: .user).map(\.summary)
    }

    /// Starts a Note with the cursor in it.
    private func start() throws -> NotePageModel {
        notes.startNote()
        let page = try #require(notes.page)
        page.beginWriting()
        return page
    }

    private func open(_ title: String, body: String = "") async throws -> NotePageModel {
        let note = try await commands.execute(CreateNote(title: title, body: body), as: .user)
        await notes.refresh()
        notes.open(note.id)
        await notes.settle()
        return try #require(notes.page)
    }

    // MARK: A new Note

    @Test func aNewNoteIsAnEmptyPageWithTheCursorInItAndIsNotStoredYet() async throws {
        let page = try start()

        #expect(page.wantsCursor)
        #expect(page.text.isEmpty)
        #expect(notes.shownNotes.map(\.id) == [page.noteID])
        #expect(try await titles().isEmpty)
    }

    @Test func whatIsTypedIsSavedAfterAPause() async throws {
        let page = NotePageModel(commands: commands, pause: .milliseconds(5))
        page.beginWriting()
        page.type("Plan")
        page.type("Plan\nShip it")

        for _ in 0..<400 where try await titles().isEmpty { try await _Concurrency.Task.sleep(for: .milliseconds(5)) }
        #expect(try await titles() == ["Plan"])
        #expect(try await log().count == 1)
    }

    @Test func theListShowsWhatIsBeingTyped() async throws {
        let page = try start()
        page.type("Plan\nShip it")

        #expect(notes.shownNotes.map(\.title) == ["Plan"])
        #expect(notes.shownNotes.map(\.body) == ["Ship it"])
    }

    @Test func goingToAnotherNoteSavesTheOneThatIsLeft() async throws {
        let page = try start()
        page.type("First")
        notes.startNote()
        await notes.settle()

        #expect(notes.page !== page)
        #expect(try await titles() == ["First"])
    }

    @Test func aNoteLeftEmptyIsNotKept() async throws {
        let old = try await open("Old")
        let page = try start()
        page.type("oops")
        await page.saveChangedTexts()
        page.type(" ")
        notes.leaveText()
        await notes.settle()

        #expect(notes.page?.noteID == old.noteID)
        #expect(notes.shownNotes.map(\.title) == ["Old"])
        #expect(try await commands.execute(ListTrash(), as: .user).isEmpty)
        #expect(try await log() == ["Created Note “Old”"])
    }

    @Test func anotherNewNoteWhileOneIsEmptyIsTheSame() async throws {
        let page = try start()
        page.cursorIsPlaced()
        await page.endWriting()
        notes.startNote()

        #expect(notes.page === page)
        #expect(page.wantsCursor)
    }

    @Test func aNewNoteGoesIntoTheProjectTheListShows() async throws {
        let project = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        await notes.refresh()
        notes.filter = .project(id: project.id)
        try start().type("Plan")
        await notes.page?.saveTexts()

        #expect(try await commands.execute(ListNotes(projectKey: "ORG"), as: .user).map(\.title) == ["Plan"])
    }

    @Test func aProjectChosenBeforeTheFirstWordIsKept() async throws {
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        let page = try start()
        await page.refresh()
        await page.setProject(key: "ORG")
        page.type("Plan")
        await page.saveTexts()

        #expect(try await commands.execute(ListNotes(projectKey: "ORG"), as: .user).map(\.title) == ["Plan"])
    }

    @Test func anEmptyPageStartedInAnotherProjectIsNotUsedAgain() async throws {
        let project = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        await notes.refresh()
        _ = try start()
        notes.filter = .project(id: project.id)
        notes.startNote()

        #expect(notes.page?.project == project)
    }

    @Test func aNoteEmptiedBeforeLeavingTheAppIsNotKept() async throws {
        let page = try start()
        page.type("x")
        await page.saveChangedTexts()
        page.type("")
        await page.saveChangedTexts()
        #expect(try await titles().isEmpty)
        #expect(!page.isGone)

        page.type("Plan")
        await page.saveChangedTexts()
        #expect(try await titles() == ["Plan"])
    }

    // MARK: Writing in a Note

    @Test func pausesAndLeavingTheAppDoNotEndAStretch() async throws {
        let page = try await open("Plan", body: "one")
        page.beginWriting()
        for text in ["Plan\none two", "Plan\none two three"] {
            page.type(text)
            await page.saveChangedTexts()
        }
        await page.endWriting()
        page.beginWriting()
        page.type("Plan\nfour")
        await page.endWriting()

        #expect(try await log() == ["Changed Note “Plan”", "Changed Note “Plan”", "Created Note “Plan”"])
    }

    @Test func savingDoesNotTouchWhatIsTyped() async throws {
        let page = try start()
        page.type("Plan ")
        await page.saveChangedTexts()
        #expect(page.text == "Plan ")
        page.type("Plan\n")
        await page.saveChangedTexts()
        #expect(page.text == "Plan\n")
        #expect(!page.changedElsewhere)
    }

    @Test func aChangeFromElsewhereDoesNotReplaceTheTextWhileTheUserIsInIt() async throws {
        let page = try await open("Plan", body: "mine")
        page.beginWriting()
        try await changeOnAnotherDevice(page.noteID, body: "theirs")
        await page.refresh()

        #expect(page.text == "Plan\nmine")
        #expect(page.changedElsewhere)
        await page.endWriting()
        #expect(page.text == "Plan\ntheirs")
        #expect(!page.changedElsewhere)
        #expect(try await log().count == 1)
    }

    @Test func whatTheUserTypesWinsAndTheOtherVersionIsOffered() async throws {
        let page = try await open("Plan", body: "mine")
        page.beginWriting()
        page.type("Plan\nmine too")
        try await changeOnAnotherDevice(page.noteID, body: "theirs")
        await page.saveChangedTexts()

        #expect(page.text == "Plan\nmine too")
        await page.refresh()
        #expect(try await commands.execute(GetNote(note: page.noteID), as: .user).note.body == "mine too")
    }

    @Test func theUserCanTakeTheOtherVersion() async throws {
        let page = try await open("Plan", body: "mine")
        page.beginWriting()
        page.type("Plan\nmine too")
        try await changeOnAnotherDevice(page.noteID, body: "theirs")
        await page.refresh()
        #expect(page.changedElsewhere)
        await page.saveChangedTexts()
        page.takeOtherVersion()
        await page.endWriting()

        #expect(page.text == "Plan\ntheirs")
        #expect(try await commands.execute(GetNote(note: page.noteID), as: .user).note.body == "theirs")
    }

    @Test func aChangeFromElsewhereShowsWhenTheUserIsNotWriting() async throws {
        let page = try await open("Plan", body: "old")
        try await changeOnAnotherDevice(page.noteID, body: "new")
        await page.refresh()

        #expect(page.text == "Plan\nnew")
    }

    @Test func aNoteDeletedElsewhereGivesWayToTheNextOne() async throws {
        let first = try await open("First")
        let second = try await open("Second")
        _ = try await commands.execute(DeleteNote(note: second.noteID), as: .agent(name: "Claude"))
        await notes.refresh()
        await notes.settle()

        #expect(notes.page?.noteID == first.noteID)
    }

    @Test func aNoteDeletedElsewhereStaysOpenWhileTheUserWritesAndComesBack() async throws {
        _ = try await open("Other")
        let page = try await open("Plan")
        page.beginWriting()
        _ = try await commands.execute(DeleteNote(note: page.noteID), as: .agent(name: "Claude"))
        await notes.refresh()
        #expect(notes.page === page)
        #expect(page.isGone)

        page.type("Plan\nmore")
        notes.open(try #require(notes.shownNotes.first { $0.title == "Other" }).id)
        await notes.settle()
        #expect(try await commands.execute(GetNote(note: page.noteID), as: .user).note.body == "more")
    }

    @Test func theOtherVersionIsStillOfferedAfterTheUserLeftTheText() async throws {
        let page = try await open("Plan", body: "mine")
        page.beginWriting()
        page.type("Plan\nmine too")
        try await changeOnAnotherDevice(page.noteID, body: "theirs")
        await page.refresh()
        await page.endWriting()

        #expect(page.text == "Plan\nmine too")
        #expect(page.changedElsewhere)
        page.takeOtherVersion()
        await page.saveTexts()
        #expect(try await commands.execute(GetNote(note: page.noteID), as: .user).note.body == "theirs")
    }

    @Test func aNoteDeletedWhileItIsWrittenGoesToTrashWithItsText() async throws {
        let page = try await open("Plan")
        page.beginWriting()
        page.type("Plan\nmore")
        await notes.moveToTrash([page.noteID])

        #expect(notes.page == nil)
        #expect(try await commands.execute(ListTrash(), as: .user).count == 1)
        _ = try await commands.execute(RestoreFromTrash(item: page.noteID), as: .user)
        #expect(try await commands.execute(GetNote(note: page.noteID), as: .user).note.body == "more")
    }

    @Test func aSearchThatDoesNotFindTheOpenNoteLeavesItOpen() async throws {
        let page = try await open("Plan")
        notes.searchText = "nothing like it"
        await notes.refresh()

        #expect(notes.page === page)
        #expect(notes.shownNotes.isEmpty)
    }

    @Test func anAppThatQuitsSavesWhatWasTypedLast() async throws {
        let page = try start()
        #expect(page.savingBeforeQuitting == nil)
        page.type("Plan")
        await page.savingBeforeQuitting?()

        #expect(try await titles() == ["Plan"])
    }

    private func changeOnAnotherDevice(_ id: Note.ID, body: String) async throws {
        var note = try await commands.execute(GetNote(note: id), as: .user).note
        note.body = body
        await store.receiveRemote([.save(.note(note))])
        for _ in 0..<400 {
            if try await commands.execute(GetNote(note: id), as: .user).note.body == body { return }
            try await _Concurrency.Task.sleep(for: .milliseconds(2))
        }
    }
}
