import Foundation
import OrganaiserCore
import Testing

struct NoteTests {
    @Test func theUserCreatesANoteInMarkdownAndSeesItInTheList() async throws {
        let commands = makeCommandLayer()

        let note = try await commands.execute(
            CreateNote(title: " Ideas ", body: "# Ideas\n- **Bold** move\n"), as: .user)

        #expect(note.title == "Ideas")
        #expect(note.body == "# Ideas\n- **Bold** move\n")
        #expect(note.projectID == nil)
        let notes = try await commands.execute(ListNotes(), as: .user)
        #expect(notes.map(\.title) == ["Ideas"])
    }

    @Test func aNoteNeedsATitle() async throws {
        let commands = makeCommandLayer()

        await #expect(throws: CommandError.validation(field: "title", message: "A Note needs a title.")) {
            try await commands.execute(CreateNote(title: "  ", body: "Text"), as: .user)
        }
        #expect(try await commands.execute(ListNotes(), as: .user).isEmpty)
    }

    @Test func aNoteCanBeCreatedInAProject() async throws {
        let commands = makeCommandLayer()
        let project = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)

        let note = try await commands.execute(CreateNote(title: "Roadmap", projectKey: "org"), as: .user)

        #expect(note.projectID == project.id)
        #expect(note.body.isEmpty)
    }

    @Test func aNoteInAnUnknownProjectIsRefused() async throws {
        let commands = makeCommandLayer()

        await #expect(throws: CommandError.notFound("Project XYZ")) {
            try await commands.execute(CreateNote(title: "Roadmap", projectKey: "xyz"), as: .user)
        }
    }

    @Test func notesAreListedMostRecentlyChangedFirst() async throws {
        let clock = FixedWallClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let commands = CommandLayer(store: InMemoryTrackerStore(), clock: clock)
        _ = try await commands.execute(CreateNote(title: "First"), as: .user)
        clock.advance(by: 60)
        _ = try await commands.execute(CreateNote(title: "Second"), as: .user)

        let notes = try await commands.execute(ListNotes(), as: .user)

        #expect(notes.map(\.title) == ["Second", "First"])
    }

    @Test func theListCanShowOneProjectsNotesOrNotesWithoutAProject() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(CreateNote(title: "Roadmap", projectKey: "ORG"), as: .user)
        _ = try await commands.execute(CreateNote(title: "Groceries"), as: .user)

        let inProject = try await commands.execute(ListNotes(projectKey: "org"), as: .user)
        let withoutProject = try await commands.execute(ListNotes(withoutProject: true), as: .user)

        #expect(inProject.map(\.title) == ["Roadmap"])
        #expect(withoutProject.map(\.title) == ["Groceries"])
    }

    @Test func filteringByAProjectAndWithoutAProjectAtOnceIsRefused() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(ListNotes(projectKey: "ORG", withoutProject: true), as: .user)
        }

        guard case .validation(field: "withoutProject", _) = error else {
            Issue.record("Expected a validation error, got \(String(describing: error))")
            return
        }
    }
}
