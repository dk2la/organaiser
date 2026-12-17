import Foundation
import OrganaiserCore
import Testing

/// Notes on the Project screen, Note commands in the Activity log, and undoing them.
struct NoteActivityTests {
    private func latestEntry(_ commands: CommandLayer) async throws -> ActivityEntry {
        try #require(try await commands.execute(ListActivityLog(), as: .user).first)
    }

    @Test func theProjectScreenListsTheProjectsNotes() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(CreateProject(name: "Home", key: "HOME"), as: .user)
        _ = try await commands.execute(CreateNote(title: "Roadmap", projectKey: "ORG"), as: .user)
        _ = try await commands.execute(CreateNote(title: "Garden", projectKey: "HOME"), as: .user)
        _ = try await commands.execute(CreateNote(title: "Loose idea"), as: .user)

        let details = try await commands.execute(GetProject(projectKey: "ORG"), as: .user)

        #expect(details.notes.map(\.title) == ["Roadmap"])
    }

    @Test func creatingANoteIsLoggedWithItsActor() async throws {
        let commands = makeCommandLayer()

        _ = try await commands.execute(CreateNote(title: "Roadmap"), as: .agent(name: "Claude"))

        let entry = try await latestEntry(commands)
        #expect(entry.commandName == "create_note")
        #expect(entry.actor == .agent(name: "Claude"))
        #expect(entry.summary == "Created Note “Roadmap”")
    }

    @Test func undoingTheCreationOfANoteRemovesIt() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateNote(title: "Roadmap"), as: .user)

        try await commands.execute(UndoChange(entryID: try await latestEntry(commands).id), as: .user)

        #expect(try await commands.execute(ListNotes(), as: .user).isEmpty)
    }

    @Test func editingANoteIsLoggedAndCanBeUndone() async throws {
        let commands = makeCommandLayer()
        let note = try await commands.execute(CreateNote(title: "Roadmap", body: "v1"), as: .user)
        _ = try await commands.execute(EditNote(note: note.id, title: "Plan", body: "v2"), as: .user)
        let edit = try await latestEntry(commands)
        #expect(edit.commandName == "edit_note")
        #expect(edit.summary == "Changed Note “Plan”")

        try await commands.execute(UndoChange(entryID: edit.id), as: .user)

        #expect(try await commands.execute(GetNote(note: note.id), as: .user).note == note)
    }

    @Test func movingANoteIntoAProjectIsLoggedAndCanBeUndone() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        let note = try await commands.execute(CreateNote(title: "Roadmap"), as: .user)
        _ = try await commands.execute(SetNoteProject(note: note.id, projectKey: "ORG"), as: .agent(name: "Claude"))
        let move = try await latestEntry(commands)
        #expect(move.commandName == "set_note_project")
        #expect(move.actor == .agent(name: "Claude"))

        try await commands.execute(UndoChange(entryID: move.id), as: .user)

        #expect(try await commands.execute(GetProject(projectKey: "ORG"), as: .user).notes.isEmpty)
    }

    @Test func aProjectThatHasNotesCannotBeUncreated() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        let created = try await latestEntry(commands)
        _ = try await commands.execute(CreateNote(title: "Roadmap", projectKey: "ORG"), as: .user)

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(UndoChange(entryID: created.id), as: .user)
        }

        guard case .cannotUndo(let message) = error else {
            Issue.record("Expected cannotUndo, got \(String(describing: error))")
            return
        }
        #expect(message == "This change can no longer be undone: the Project still has Notes, such as “Roadmap”.")
        #expect(try await commands.execute(ListProjects(), as: .user).map(\.key) == ["ORG"])
    }

    @Test func notesSurviveARestart() async throws {
        let store = InMemoryTrackerStore()
        let note = try await makeCommandLayer(store: store).execute(
            CreateNote(title: "Roadmap", body: "**bold**"), as: .user)

        let restarted = makeCommandLayer(store: store)

        #expect(try await restarted.execute(ListNotes(), as: .user) == [note])
    }
}
