import Foundation
import OrganaiserCore
import Testing

/// Tasks that come from a Note: the Task links back to the Note and the Note lists its Tasks.
struct NoteTasksTests {
    @Test func aTaskCreatedFromANoteIsListedOnTheNoteInCreationOrder() async throws {
        let commands = makeCommandLayer()
        let note = try await commands.execute(CreateNote(title: "Ideas"), as: .user)
        _ = try await commands.execute(CreateTask(title: "First", note: note.id), as: .user)
        _ = try await commands.execute(CreateTask(title: "Unrelated"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Second", note: note.id), as: .user)

        let details = try await commands.execute(GetNote(note: note.id), as: .user)

        #expect(details.tasks.map(\.title) == ["First", "Second"])
        let unrelated = try await commands.execute(GetTask(task: "T-2"), as: .user)
        #expect(unrelated.task.noteID == nil)
        #expect(unrelated.note == nil)
    }

    @Test func aTaskCannotComeFromAMissingOrTrashedNote() async throws {
        let commands = makeCommandLayer()
        let note = try await commands.execute(CreateNote(title: "Ideas"), as: .user)
        _ = try await commands.execute(DeleteNote(note: note.id), as: .user)

        await #expect(throws: CommandError.notFound("The Note")) {
            try await commands.execute(CreateTask(title: "First", note: UUID()), as: .user)
        }
        await #expect(throws: CommandError.inTrash("Note “Ideas”")) {
            try await commands.execute(CreateTask(title: "First", note: note.id), as: .user)
        }
    }

    @Test func tasksInTrashAreNotListedOnTheNote() async throws {
        let commands = makeCommandLayer()
        let note = try await commands.execute(CreateNote(title: "Ideas"), as: .user)
        _ = try await commands.execute(CreateTask(title: "First", note: note.id), as: .user)
        _ = try await commands.execute(CreateTask(title: "Second", note: note.id), as: .user)

        _ = try await commands.execute(DeleteTask(task: "T-1"), as: .user)

        let details = try await commands.execute(GetNote(note: note.id), as: .user)
        #expect(details.tasks.map(\.title) == ["Second"])
    }

    @Test func aTaskWhoseNoteIsInTrashNoLongerShowsTheNote() async throws {
        let commands = makeCommandLayer()
        let note = try await commands.execute(CreateNote(title: "Ideas"), as: .user)
        _ = try await commands.execute(CreateTask(title: "First", note: note.id), as: .user)

        _ = try await commands.execute(DeleteNote(note: note.id), as: .user)

        let task = try await commands.execute(GetTask(task: "T-1"), as: .user)
        #expect(task.task.noteID == note.id)
        #expect(task.note == nil)
    }
}
