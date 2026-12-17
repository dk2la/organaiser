import Foundation
import OrganaiserCore
import Testing

/// Editing Proposal cards on the Capture screen.
@MainActor
struct CaptureModelEditTests {
    private func submitted(
        _ replies: [[LLMToolCall]], calendar: InMemoryCalendarStore = InMemoryCalendarStore(),
        before setUp: (CommandLayer) async throws -> Void = { _ in }
    ) async throws -> CaptureModel {
        let testbed = CaptureTestbed(llm: FakeCaptureLLM(replies: replies), calendar: calendar)
        try await setUp(testbed.commands)
        let model = CaptureModel(service: testbed.service)
        model.transcript = "Something"
        await model.submit()
        return model
    }

    @Test func editingAndChangingTheTypeUpdateTheCard() async throws {
        let model = try await submitted([[.createTask(title: "By milk"), .createTask(title: "Dentist")]])
        let proposals = try #require(model.capture?.proposals)

        await model.edit(proposals[0], to: .createTask(CreateTask(title: "Buy milk")))
        await model.changeType(of: proposals[1], to: .event)

        #expect(model.capture?.proposals.map(\.title) == ["Buy milk", "Dentist"])
        #expect(model.capture?.proposals.map(\.typeName) == ["Task", "Event"])
        #expect(model.capture?.proposals.map(\.isEdited) == [true, true])
        #expect(model.errorMessage == nil)

        await model.confirm(proposals[0])
        #expect(model.capture?.proposals.map(\.state) == [.editedAndConfirmed, .pending])
    }

    @Test func aRefusedTypeChangeShowsWhy() async throws {
        let model = try await submitted([[.createTask(title: "Buy milk")]])
        let proposal = try #require(model.capture?.proposals.first)

        await model.changeType(of: proposal, to: .project)

        #expect(model.errorMessage == "A Task Proposal cannot become a Project.")
        #expect(model.capture?.proposals.first?.typeName == "Task")
    }

    @Test func theEditorOffersTheProjectsAndTheWritableCalendars() async throws {
        let readOnly = CalendarInfo(
            id: "birthdays", title: "Birthdays", color: CalendarColor(red: 0, green: 0, blue: 0), isWritable: false)
        let model = try await submitted(
            [[.createTask(title: "Buy milk")]],
            calendar: InMemoryCalendarStore(calendars: [.home, .work, readOnly], defaultCalendarID: "work")
        ) { commands in
            _ = try await commands.execute(CreateProject(name: "Home", key: "HOME"), as: .user)
        }

        let choices = await model.editingChoices()

        #expect(choices.projects.map(\.key) == ["HOME"])
        #expect(choices.calendars.map(\.title) == ["Home", "Work"])
    }

    @Test func withoutCalendarAccessTheEditorStillOffersTheProjects() async throws {
        let model = try await submitted(
            [[.createTask(title: "Buy milk")]],
            calendar: InMemoryCalendarStore(authorization: .denied, answerToRequest: .denied, calendars: [.home])
        ) { commands in
            _ = try await commands.execute(CreateProject(name: "Home", key: "HOME"), as: .user)
        }

        let choices = await model.editingChoices()

        #expect(choices.projects.map(\.key) == ["HOME"])
        #expect(choices.calendars.isEmpty)
    }

    @Test func aTaskProposalFromANoteCanBeEditedOnTheNoteScreen() async throws {
        let testbed = CaptureTestbed(llm: FakeCaptureLLM(replies: [[.createTask(title: "By seeds")]]))
        let note = try await testbed.commands.execute(CreateNote(title: "Garden", body: "Seeds"), as: .user)
        let model = NoteTasksModel(service: testbed.service, noteID: note.id)
        await model.generate()
        let proposal = try #require(model.batch?.proposals.first)

        await model.edit(proposal, to: .createTask(CreateTask(title: "Buy seeds")))
        await model.confirm(proposal)

        #expect(model.batch?.proposals.map(\.state) == [.editedAndConfirmed])
        let details = try await testbed.commands.execute(GetNote(note: note.id), as: .user)
        #expect(details.tasks.map(\.title) == ["Buy seeds"])
    }
}
