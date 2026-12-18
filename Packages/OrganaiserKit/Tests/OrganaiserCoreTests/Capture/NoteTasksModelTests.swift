import Foundation
import OrganaiserCore
import Testing

/// The "Generate Tasks" part of the Note screen: Task Proposals for one Note, confirmed one by one.
@MainActor
struct NoteTasksModelTests {
    @Test func generatingShowsTheProposalsAndConfirmingCreatesTheTask() async throws {
        let testbed = CaptureTestbed(llm: FakeCaptureLLM(replies: [[
            .createTask(title: "Buy seeds"), .createTask(title: "Fix the fence")
        ]]))
        let note = try await testbed.commands.execute(CreateNote(title: "Garden", body: "Seeds, fence"), as: .user)
        let model = NoteTasksModel(service: testbed.service, noteID: note.id)

        await model.generate()
        let proposals = try #require(model.batch?.proposals)
        await model.confirm(proposals[0])
        await model.discard(proposals[1])

        #expect(model.batch?.proposals.map(\.state) == [.confirmed, .discarded])
        #expect(model.errorMessage == nil)
        let details = try await testbed.commands.execute(GetNote(note: note.id), as: .user)
        #expect(details.tasks.map(\.title) == ["Buy seeds"])
    }

    @Test func openingTheNoteAgainShowsItsLatestProposals() async throws {
        let testbed = CaptureTestbed(llm: FakeCaptureLLM(replies: [[.createTask(title: "Buy seeds")]]))
        let note = try await testbed.commands.execute(CreateNote(title: "Garden"), as: .user)
        await NoteTasksModel(service: testbed.service, noteID: note.id).generate()

        let reopened = NoteTasksModel(service: testbed.service, noteID: note.id)
        await reopened.load()

        #expect(reopened.batch?.proposals.map(\.title) == ["Buy seeds"])
    }

    @Test func aFailureShowsAMessageAndCanBeRetried() async throws {
        let llm = FakeCaptureLLM(replies: [[.createTask(title: "Buy seeds")]])
        await llm.failNextCall(with: .missingAPIKey)
        let testbed = CaptureTestbed(llm: llm)
        let note = try await testbed.commands.execute(CreateNote(title: "Garden"), as: .user)
        let model = NoteTasksModel(service: testbed.service, noteID: note.id)

        await model.generate()
        #expect(model.errorMessage != nil)
        #expect(model.canRetry)

        await model.retry()
        #expect(model.errorMessage == nil)
        #expect(model.batch?.proposals.map(\.title) == ["Buy seeds"])
    }
}
