import Foundation
@testable import OrganaiserCore
import Testing

/// "Find Tasks and Events" in a Note: the rows under it and the keys for them.
@MainActor
struct NoteFindingsTests {
    private static let call = LLMToolCall.call(
        "create_event", ["title": "Call with Anna", "start": "2026-12-18T15:00"])
    private static let coffee = LLMToolCall.createTask(title: "Buy coffee")
    private static let seeds = LLMToolCall.createTask(title: "Buy seeds")

    private func bed(_ replies: [LLMToolCall]..., body: String = "Seeds, coffee") async throws -> NotesTestbed {
        let bed = NotesTestbed(llm: FakeCaptureLLM(replies: replies))
        try await bed.write("Plan", body: body)
        return bed
    }

    private func found(_ bed: NotesTestbed) throws -> NoteFindingsModel { try #require(bed.notes.page?.found) }

    private func tasks(_ bed: NotesTestbed) async throws -> [String] { try await bed.capture.taskTitles().sorted() }

    @Test func nothingIsCreatedBeforeItIsAdded() async throws {
        let bed = try await bed([Self.call, Self.coffee])
        await bed.press(.us(.return, [.command]))
        let found = try found(bed)

        #expect(found.rows.map(\.title) == ["Call with Anna", "Buy coffee"])
        #expect(found.rows.map(\.type) == [.event, .task])
        #expect(found.countLeft == 2)
        #expect(found.isActive)
        #expect(found.highlightedID == found.rows[0].id)
        #expect(try await tasks(bed).isEmpty)
    }

    @Test func returnAddsTheHighlightedOneAndGoesOnToTheNextLeft() async throws {
        let bed = try await bed([Self.call, Self.coffee, Self.seeds])
        await bed.press(.us(.return, [.command]))
        let found = try found(bed)

        await bed.press(.us("j"), .us("j"), .us("j"), .us("k"))
        #expect(found.highlightedID == found.rows[1].id)
        await bed.press(.us(.return))
        #expect(found.rows.map(\.isAdded) == [false, true, false])
        #expect(try await tasks(bed) == ["Buy coffee"])
        #expect(found.highlightedID == found.rows[0].id)
        await bed.press(.us(.return), .us(.return))
        #expect(found.countLeft == 0)
        #expect(!found.isActive)
    }

    @Test func quickPressesAddOneRowEach() async throws {
        let bed = try await bed([Self.coffee, Self.seeds])
        await bed.press(.us(.return, [.command]))
        _ = bed.actions.press(.us(.return), at: 0)
        _ = bed.actions.press(.us(.return), at: 0)
        await bed.settle()
        #expect(try await tasks(bed) == ["Buy coffee", "Buy seeds"])
    }

    @Test func commandReturnAddsAllThatAreLeft() async throws {
        let bed = try await bed([Self.call, Self.coffee])
        await bed.press(.us(.return, [.command]), .us(.return, [.command]))

        #expect(try found(bed).countLeft == 0)
        #expect(bed.actions.notice == "All added")
        #expect(try await tasks(bed) == ["Buy coffee"])
        let task = try await bed.commands.execute(GetTask(task: "T-1"), as: .user).task
        #expect(task.noteID == bed.notes.page?.noteID)
    }

    @Test func escapeLeavesTheRowsAndTheKeysAreForTheListAgain() async throws {
        let bed = try await bed([Self.coffee])
        try await bed.write("Newer")
        await bed.press(.us("j"), .us(.return, [.command]), .us(.escape))
        #expect(try !found(bed).isActive)
        await bed.press(.us("k"))
        #expect(bed.open == "Newer")
    }

    @Test func writingOnLeavesTheRows() async throws {
        let bed = try await bed([Self.coffee])
        await bed.press(.us(.return, [.command]))
        bed.notes.page?.beginWriting()
        #expect(try !found(bed).isActive)
    }

    @Test func whatIsBeingWrittenIsSavedAndLookedThrough() async throws {
        let bed = try await bed([Self.coffee], body: "")
        bed.notes.page?.beginWriting()
        bed.notes.page?.type("Plan\nbuy coffee")
        #expect(await bed.press(.us(.return, [.command]), target: .text))
        #expect(await bed.capture.llm.requests.first?.transcript == "Plan\n\nbuy coffee")
        #expect(try found(bed).isActive)
    }

    @Test func aRowCanBeDismissedOrEdited() async throws {
        let bed = try await bed([Self.coffee, Self.seeds])
        await bed.press(.us(.return, [.command]))
        let found = try found(bed)
        await found.dismiss(found.rows[0].id)
        #expect(found.rows.map(\.title) == ["Buy seeds"])
        #expect(found.highlightedID == found.rows[0].id)
        await found.edit(found.rows[0].id, to: .createTask(CreateTask(title: "Buy tomato seeds")))
        await bed.press(.us(.return))
        #expect(try await tasks(bed) == ["Buy tomato seeds"])
    }

    @Test func proposalsStayWithTheNote() async throws {
        let bed = try await bed([Self.coffee, Self.seeds])
        await bed.press(.us(.return, [.command]), .us(.return))
        let again = NoteFindingsModel(commands: bed.commands, noteID: try #require(bed.notes.page?.noteID))
        await again.refresh()
        #expect(again.rows.map(\.title) == ["Buy coffee", "Buy seeds"])
        #expect(again.rows.map(\.isAdded) == [true, false])
        #expect(!again.isActive)
    }

    @Test func lookingAgainKeepsWhatWasAddedOrEdited() async throws {
        let bed = try await bed([Self.coffee, Self.seeds, Self.call], [.createTask(title: "New one")])
        await bed.press(.us(.return, [.command]), .us(.return))
        let found = try found(bed)
        await found.edit(found.rows[1].id, to: .createTask(CreateTask(title: "Edited")))
        bed.capture.clock.advance(by: 60)
        await found.find()
        #expect(found.rows.map(\.title) == ["New one", "Buy coffee", "Edited"])
        #expect(found.highlightedID == found.rows[0].id)
    }

    @Test func aTaskThatIsGoneIsNoLongerListedAndUndoBringsBackTheProposal() async throws {
        let bed = try await bed([Self.coffee])
        await bed.press(.us(.return, [.command]), .us(.return))
        let found = try found(bed)
        #expect(found.countLeft == 0)
        await bed.press(.us("z", [.command]))
        #expect(found.countLeft == 1)
        await found.add(found.rows[0].id)
        let task = try #require(found.rows.first?.item?.itemID)
        _ = try await bed.commands.execute(DeleteTask(task: task.uuidString), as: .user)
        await bed.refresh()
        #expect(found.rows.isEmpty)
    }

    @Test func anAddedEventCanBeUndoneAndOpened() async throws {
        let bed = try await bed([Self.call])
        await bed.press(.us(.return, [.command]), .us(.return))
        let found = try found(bed)
        await bed.screen.open(found.rows[0])
        guard case .showEvent(let event)? = bed.actions.navigator.request else {
            Issue.record("Expected the Event to open")
            return
        }
        #expect(event.title == "Call with Anna")
        bed.actions.navigator.show(.notes)
        await bed.press(.us("z", [.command]))
        #expect(found.countLeft == 1)
    }

    @Test func returnOnAnAddedTaskOpensIt() async throws {
        let bed = try await bed([Self.coffee, Self.seeds])
        await bed.press(.us(.return, [.command]), .us(.return), .us("k"), .us(.return))
        let task = try await bed.commands.execute(GetTask(task: "T-1"), as: .user).task
        #expect(bed.actions.navigator.openTask == task.id)
    }

    // MARK: When it does not work

    @Test func aMissingKeyIsSaidInOneLineWithAWayToFixIt() async throws {
        let bed = try await bed([Self.coffee])
        await bed.capture.llm.failNextCall(with: .missingAPIKey)
        await bed.press(.us(.return, [.command]))
        let found = try found(bed)
        #expect(found.problem?.message == CaptureLLMError.missingAPIKey.localizedDescription)
        #expect(found.problem?.fix == .openSettings)
        #expect(!found.isActive)
        #expect(bed.listed == ["Plan"])
        #expect(bed.actions.notice == nil)

        await bed.press(.us(.return, [.command]))
        #expect(found.problem == nil)
        #expect(found.rows.map(\.title) == ["Buy coffee"])
        #expect(try await bed.capture.service.proposals(inNote: found.noteID).count == 1)
    }

    @Test func anotherFailureCanBeTriedAgain() async throws {
        let bed = try await bed([])
        await bed.capture.llm.failNextCall(with: .http(status: 500, message: nil))
        await bed.press(.us(.return, [.command]))
        #expect(try found(bed).problem?.fix == .findAgain)
    }

    @Test func aNoteWithNothingToDoSaysSo() async throws {
        let bed = try await bed([])
        await bed.press(.us(.return, [.command]))
        #expect(bed.actions.notice == "Nothing to turn into Tasks yet")
        #expect(try !found(bed).isActive)
    }

    @Test func anEmptyNoteIsNotSentAnywhere() async throws {
        let bed = NotesTestbed()
        bed.notes.startNote()
        await bed.press(.us(.return, [.command]))
        #expect(bed.actions.notice == "Nothing to turn into Tasks yet")
        #expect(await bed.capture.llm.requests.isEmpty)
    }

    @Test func anEventThatCannotBeAddedDoesNotKeepBackTheTasks() async throws {
        let bed = NotesTestbed(
            llm: FakeCaptureLLM(replies: [[Self.call, Self.coffee]]),
            calendar: InMemoryCalendarStore(authorization: .denied, answerToRequest: .denied, calendars: []))
        try await bed.write("Plan")
        await bed.press(.us(.return, [.command]), .us(.return, [.command]))
        let found = try found(bed)
        #expect(found.rows.map(\.isAdded) == [false, true])
        #expect(found.problem != nil)
        #expect(bed.actions.notice != "All added")
    }

    @Test func severalMarkedNotesAreAllLookedThrough() async throws {
        let bed = NotesTestbed(llm: FakeCaptureLLM(replies: [[Self.coffee], [Self.seeds]]))
        try await bed.write("One", "Two")
        await bed.press(.us("x"), .us("j"), .us("x"), .us(.return, [.command]))
        #expect(bed.actions.notice == "2 found in 2 notes")
        #expect(try found(bed).rows.map(\.title) == ["Buy seeds"])
    }
}
