import Foundation
import OrganaiserCore
import Testing

/// Generate Tasks from a Note: the Note's text goes to the (fake) LLM, Task Proposals come back with
/// the Note as their source, and confirmed Tasks link back to the Note.
struct NoteTaskProposalTests {
    private func makeNote(
        _ testbed: CaptureTestbed, title: String = "Garden ideas",
        body: String = "- Buy seeds\n- Fix the fence", projectKey: String? = nil
    ) async throws -> Note {
        try await testbed.commands.execute(CreateNote(title: title, body: body, projectKey: projectKey), as: .user)
    }

    @Test func generatingTasksFromANoteMakesTaskProposalsWithTheNoteAsSource() async throws {
        let llm = FakeCaptureLLM(replies: [[.createTask(title: "Buy seeds"), .createTask(title: "Fix the fence")]])
        let testbed = CaptureTestbed(llm: llm)
        let note = try await makeNote(testbed)

        let batch = try await testbed.service.generateTasks(fromNote: note.id)

        #expect(batch.noteID == note.id)
        #expect(batch.status == .processed)
        #expect(batch.proposals.map(\.title) == ["Buy seeds", "Fix the fence"])
        #expect(batch.proposals.allSatisfy { $0.state == .pending && $0.typeName == "Task" })
        #expect(try await testbed.taskTitles().isEmpty)
        let request = try #require(await llm.requests.first)
        #expect(request.tools.map(\.name) == ["create_task"])
        #expect(request.transcript.contains("Garden ideas"))
        #expect(request.transcript.contains("- Fix the fence"))
        // The link to the Note is set by Organaiser, not chosen by the LLM.
        guard case .object(let arguments) = request.tools[0].parameters else {
            Issue.record("Expected an object schema")
            return
        }
        #expect(arguments.map(\.name) == ["title", "deadline", "plannedDate", "priority"])
    }

    @Test func confirmedTasksLinkBackToTheNoteAndTheNoteListsThem() async throws {
        let testbed = CaptureTestbed(llm: FakeCaptureLLM(replies: [[
            .createTask(title: "Buy seeds"), .createTask(title: "Fix the fence")
        ]]))
        let note = try await makeNote(testbed)
        let batch = try await testbed.service.generateTasks(fromNote: note.id)

        _ = try await testbed.service.confirm(batch.proposals[0].id, in: batch.id)
        let result = try await testbed.service.discard(batch.proposals[1].id, in: batch.id)

        #expect(result.createdItems.map(\.label) == ["Task T-1"])
        let details = try await testbed.commands.execute(GetNote(note: note.id), as: .user)
        #expect(details.tasks.map(\.title) == ["Buy seeds"])
        let task = try await testbed.commands.execute(GetTask(task: "T-1"), as: .user)
        #expect(task.task.noteID == note.id)
        #expect(task.note?.title == "Garden ideas")
    }

    @Test func tasksGetTheNotesProjectByDefault() async throws {
        let testbed = CaptureTestbed(llm: FakeCaptureLLM(replies: [[
            .createTask(title: "Buy seeds"), .createTask(title: "Fix the sync bug", projectKey: "ORG")
        ]]))
        _ = try await testbed.commands.execute(CreateProject(name: "Garden", key: "GDN"), as: .user)
        _ = try await testbed.commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        let note = try await makeNote(testbed, projectKey: "GDN")

        let batch = try await testbed.service.generateTasks(fromNote: note.id)
        _ = try await testbed.service.confirm(batch.proposals[0].id, in: batch.id)

        guard case .createTask(let first) = batch.proposals[0].command,
              case .createTask(let second) = batch.proposals[1].command else {
            Issue.record("Expected Task Proposals")
            return
        }
        #expect(first.projectKey == "GDN")
        #expect(second.projectKey == "ORG")
        let task = try await testbed.commands.execute(GetTask(task: "GDN-1"), as: .user)
        #expect(task.task.title == "Buy seeds")
    }

    @Test func onlyTasksAreProposedFromANote() async throws {
        let testbed = CaptureTestbed(llm: FakeCaptureLLM(replies: [[
            .createTask(title: "Buy seeds"),
            .call("create_note", ["title": "Another note"]),
            .call("create_project", ["name": "Garden", "key": "GDN"])
        ]]))
        let note = try await makeNote(testbed)

        let batch = try await testbed.service.generateTasks(fromNote: note.id)

        #expect(batch.proposals.map(\.title) == ["Buy seeds"])
        #expect(batch.rejectedCalls.map(\.name) == ["create_note", "create_project"])
        #expect(batch.rejectedCalls.allSatisfy { $0.reason == "From a Note, only Tasks are generated." })
    }

    @Test func noteProposalsStayOutOfTheCaptureListAndAreFoundByTheirNote() async throws {
        let testbed = CaptureTestbed(llm: FakeCaptureLLM(replies: [
            [.createTask(title: "Buy milk")], [.createTask(title: "Buy seeds")]
        ]))
        let note = try await makeNote(testbed)
        _ = try await testbed.service.capture(transcript: "Buy milk")
        let batch = try await testbed.service.generateTasks(fromNote: note.id)

        #expect(try await testbed.service.captures().map(\.transcript) == ["Buy milk"])
        #expect(try await testbed.service.taskProposals(forNote: note.id).map(\.id) == [batch.id])
    }

    @Test func aFailedGenerationIsKeptAndCanBeRetried() async throws {
        let llm = FakeCaptureLLM(replies: [[.createTask(title: "Buy seeds")]])
        await llm.failNextCall(with: .invalidResponse)
        let testbed = CaptureTestbed(llm: llm)
        let note = try await makeNote(testbed)

        await #expect(throws: CaptureError.self) { try await testbed.service.generateTasks(fromNote: note.id) }
        let failed = try #require(try await testbed.service.taskProposals(forNote: note.id).first)
        let retried = try await testbed.service.retry(failed.id)

        #expect(retried.proposals.map(\.title) == ["Buy seeds"])
        guard case .createTask(let command) = retried.proposals[0].command else { return }
        #expect(command.note == note.id)
    }

    @Test func generatingFromAMissingOrTrashedNoteFails() async throws {
        let testbed = CaptureTestbed(llm: FakeCaptureLLM(replies: []))
        let note = try await makeNote(testbed)
        _ = try await testbed.commands.execute(DeleteNote(note: note.id), as: .user)

        await #expect(throws: CaptureError.self) { try await testbed.service.generateTasks(fromNote: note.id) }
        await #expect(throws: CaptureError.self) { try await testbed.service.generateTasks(fromNote: UUID()) }
        #expect(await testbed.llm.requests.isEmpty)
    }
}
