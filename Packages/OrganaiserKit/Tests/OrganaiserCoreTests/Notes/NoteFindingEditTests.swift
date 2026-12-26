import Foundation
@testable import OrganaiserCore
import Testing

/// The fields of a row under a Note: what was found is put right before it is added.
@MainActor
struct NoteFindingEditTests {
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

    @Test func theFieldsOfARowAreStoredWithReturnAndGivenUpWithEscape() async throws {
        let bed = try await bed([Self.coffee, Self.seeds])
        await bed.press(.us(.return, [.command]))
        let found = try found(bed)
        let row = found.rows[1].id

        found.startEditing(row)
        found.draft = .createTask(CreateTask(title: "Something else"))
        await bed.press(.us("k"), .us(.escape))
        #expect(found.editedID == nil)
        #expect(found.isActive)
        #expect(found.highlightedID == row)
        #expect(found.rows.map(\.title) == ["Buy coffee", "Buy seeds"])

        found.startEditing(row)
        found.draft = .createTask(CreateTask(title: "Buy tomato seeds"))
        await bed.press(.us(.return))
        #expect(found.editedID == nil)
        #expect(found.rows.map(\.title) == ["Buy coffee", "Buy tomato seeds"])
        #expect(try await tasks(bed).isEmpty)
    }

    @Test func fieldsThatCannotBeStoredStayOpen() async throws {
        let bed = try await bed([Self.coffee])
        await bed.press(.us(.return, [.command]))
        let found = try found(bed)
        found.startEditing(found.rows[0].id)
        found.draft = .createTask(CreateTask(title: " "))
        await bed.press(.us(.return))
        #expect(found.editedID != nil)
        #expect(found.problem != nil)
        #expect(await !found.addAll())
        #expect(try await tasks(bed).isEmpty)
    }

    @Test func whatIsInTheFieldsIsStoredWhenTheUserAddsAllOrGoesToAnotherNote() async throws {
        let bed = try await bed([Self.coffee, Self.seeds])
        try await bed.write("Newer")
        await bed.press(.us("j"), .us(.return, [.command]))
        let found = try found(bed)
        found.startEditing(found.rows[1].id)
        found.draft = .createTask(CreateTask(title: "Buy tomato seeds"))
        bed.notes.choose(try #require(bed.notes.shownNotes.first?.id))
        await bed.settle()
        #expect(found.rows.map(\.title) == ["Buy coffee", "Buy tomato seeds"])

        found.startEditing(found.rows[0].id)
        found.draft = .createTask(CreateTask(title: "Buy tea"))
        #expect(await found.addAll())
        #expect(try await tasks(bed) == ["Buy tea", "Buy tomato seeds"])
    }

    @Test func anEventCanBecomeATaskOfTheProjectAndBack() async throws {
        let bed = try await bed([Self.call])
        try await bed.addProjects()
        await bed.press(.us(.return, [.command]))
        let page = try #require(bed.notes.page)
        await page.setProject(key: "ORG")
        let found = page.found
        found.startEditing(found.rows[0].id)
        found.changeDraft(to: .task)
        guard case .createTask(let task)? = found.draft else { Issue.record("Not a Task"); return }
        #expect(task.title == "Call with Anna")
        #expect(task.projectKey == "ORG")
        #expect(task.plannedDate != nil)
        await found.saveEdit()
        #expect(found.rows.map(\.type) == [.task])
        found.startEditing(found.rows[0].id)
        found.changeDraft(to: .event)
        #expect(found.draft?.type == .event)
    }
}
