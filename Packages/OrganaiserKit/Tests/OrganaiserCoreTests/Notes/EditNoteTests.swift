import Foundation
import OrganaiserCore
import Testing

struct EditNoteTests {
    @Test func theUserViewsANoteWithItsProject() async throws {
        let commands = makeCommandLayer()
        let project = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        let note = try await commands.execute(CreateNote(title: "Roadmap", body: "## Q1", projectKey: "ORG"), as: .user)

        let details = try await commands.execute(GetNote(note: note.id), as: .user)

        #expect(details.note == note)
        #expect(details.project == project)
    }

    @Test func viewingAnUnknownNoteIsNotFound() async throws {
        let commands = makeCommandLayer()

        await #expect(throws: CommandError.notFound("The Note")) {
            try await commands.execute(GetNote(note: UUID()), as: .user)
        }
    }

    @Test func theUserEditsTheTitleAndBodyOfANote() async throws {
        let clock = FixedWallClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let commands = CommandLayer(store: InMemoryTrackerStore(), clock: clock)
        let note = try await commands.execute(CreateNote(title: "Draft", body: "old"), as: .user)
        clock.advance(by: 60)

        let edited = try await commands.execute(EditNote(note: note.id, title: " Plan ", body: "- new"), as: .user)

        #expect(edited.title == "Plan")
        #expect(edited.body == "- new")
        #expect(edited.createdAt == note.createdAt)
        #expect(edited.updatedAt == clock.now)
        #expect(try await commands.execute(GetNote(note: note.id), as: .user).note == edited)
    }

    @Test func editingOnlyTheBodyKeepsTheTitle() async throws {
        let commands = makeCommandLayer()
        let note = try await commands.execute(CreateNote(title: "Plan", body: "old"), as: .user)

        let edited = try await commands.execute(EditNote(note: note.id, body: ""), as: .user)

        #expect(edited.title == "Plan")
        #expect(edited.body.isEmpty)
    }

    @Test func aNoteCannotLoseItsTitle() async throws {
        let commands = makeCommandLayer()
        let note = try await commands.execute(CreateNote(title: "Plan"), as: .user)

        await #expect(throws: CommandError.validation(field: "title", message: "A Note needs a title.")) {
            try await commands.execute(EditNote(note: note.id, title: " "), as: .user)
        }
    }

    @Test func anEditThatChangesNothingIsNotLogged() async throws {
        let commands = makeCommandLayer()
        let note = try await commands.execute(CreateNote(title: "Plan", body: "text"), as: .user)

        _ = try await commands.execute(EditNote(note: note.id, title: "Plan", body: "text"), as: .user)

        #expect(try await commands.execute(ListActivityLog(), as: .user).count == 1)
        #expect(try await commands.execute(GetNote(note: note.id), as: .user).note == note)
    }

    @Test func theUserMovesANoteIntoAProjectAndOutAgain() async throws {
        let commands = makeCommandLayer()
        let project = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        let note = try await commands.execute(CreateNote(title: "Plan"), as: .user)

        let moved = try await commands.execute(SetNoteProject(note: note.id, projectKey: "org"), as: .user)
        #expect(moved.projectID == project.id)

        let cleared = try await commands.execute(SetNoteProject(note: note.id, projectKey: nil), as: .user)
        #expect(cleared.projectID == nil)
        #expect(try await commands.execute(ListNotes(withoutProject: true), as: .user).map(\.id) == [note.id])
    }

    @Test func editingAnUnknownNoteIsNotFound() async throws {
        let commands = makeCommandLayer()

        await #expect(throws: CommandError.notFound("The Note")) {
            try await commands.execute(EditNote(note: UUID(), title: "Plan"), as: .user)
        }
        await #expect(throws: CommandError.notFound("The Note")) {
            try await commands.execute(SetNoteProject(note: UUID(), projectKey: nil), as: .user)
        }
    }
}
