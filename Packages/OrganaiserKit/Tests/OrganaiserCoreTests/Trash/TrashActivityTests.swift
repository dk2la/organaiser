import Foundation
import OrganaiserCore
import Testing

struct TrashActivityTests {
    @Test func everyTrashCommandIsLoggedWithItsActorAndAReadableSummary() async throws {
        let commands = makeCommandLayer()
        let task = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        let agent = Actor.agent(name: "Claude")

        _ = try await commands.execute(DeleteTask(task: "T-1"), as: agent)
        _ = try await commands.execute(RestoreFromTrash(item: task.id), as: .user)
        _ = try await commands.execute(DeleteTask(task: "T-1"), as: .user)
        _ = try await commands.execute(DeleteFromTrash(item: task.id), as: agent)

        let log = try await commands.execute(ListActivityLog(), as: .user)
        #expect(log.prefix(4).map(\.summary) == [
            "Deleted Task T-1 “Buy milk” permanently",
            "Moved Task T-1 “Buy milk” to Trash",
            "Restored Task T-1 “Buy milk” from Trash",
            "Moved Task T-1 “Buy milk” to Trash"
        ])
        #expect(log.prefix(4).map(\.actor) == [agent, .user, .user, agent])
        #expect(log.prefix(4).map(\.commandName) == [
            "delete_from_trash", "delete_task", "restore_from_trash", "delete_task"
        ])
    }

    @Test func deletingAProjectIsOneEntryThatNamesTheProjectFirst() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Design", projectKey: "ORG"), as: .user)
        _ = try await commands.execute(CreateNote(title: "Roadmap", projectKey: "ORG"), as: .user)

        _ = try await commands.execute(DeleteProject(projectKey: "ORG"), as: .user)

        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.summary == "Moved Project ORG “Organaiser” to Trash, Moved Note “Roadmap” to Trash, "
            + "Moved Task ORG-1 “Design” to Trash")
    }

    @Test func undoingADeleteRestoresTheTask() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        _ = try await commands.execute(DeleteTask(task: "T-1"), as: .agent(name: "Claude"))
        let deletion = try #require(try await commands.execute(ListActivityLog(), as: .user).first)

        try await commands.execute(UndoChange(entryID: deletion.id), as: .user)

        let board = try await commands.execute(ListTasks(.board()), as: .user)
        #expect(board.groups.flatMap(\.tasks).map(\.title) == ["Buy milk"])
        #expect(try await commands.execute(ListTrash(), as: .user).isEmpty)
        let log = try await commands.execute(ListActivityLog(), as: .user)
        #expect(log.first?.summary == "Undo: restored Task T-1 “Buy milk” from Trash")
    }

    @Test func undoingAProjectDeleteRestoresItsTasksAndNotes() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Design", projectKey: "ORG"), as: .user)
        _ = try await commands.execute(CreateNote(title: "Roadmap", projectKey: "ORG"), as: .user)
        _ = try await commands.execute(DeleteProject(projectKey: "ORG"), as: .user)
        let deletion = try #require(try await commands.execute(ListActivityLog(), as: .user).first)

        try await commands.execute(UndoChange(entryID: deletion.id), as: .user)

        let details = try await commands.execute(GetProject(projectKey: "ORG"), as: .user)
        #expect(details.tasks.map(\.key.description) == ["ORG-1"])
        #expect(details.notes.map(\.title) == ["Roadmap"])
    }

    @Test func undoingARestoreMovesTheItemBackToTrash() async throws {
        let commands = makeCommandLayer()
        let note = try await commands.execute(CreateNote(title: "Ideas"), as: .user)
        _ = try await commands.execute(DeleteNote(note: note.id), as: .user)
        _ = try await commands.execute(RestoreFromTrash(item: note.id), as: .user)
        let restore = try #require(try await commands.execute(ListActivityLog(), as: .user).first)

        try await commands.execute(UndoChange(entryID: restore.id), as: .user)

        #expect(try await commands.execute(ListNotes(), as: .user).isEmpty)
        #expect(try await commands.execute(ListTrash(), as: .user).map(\.title) == ["Ideas"])
    }

    @Test func undoingAPermanentDeleteBringsTheProjectBackIntoTrash() async throws {
        let commands = makeCommandLayer()
        let project = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Design", projectKey: "ORG"), as: .user)
        _ = try await commands.execute(DeleteProject(projectKey: "ORG"), as: .user)
        _ = try await commands.execute(DeleteFromTrash(item: project.id), as: .user)
        let permanent = try #require(try await commands.execute(ListActivityLog(), as: .user).first)

        try await commands.execute(UndoChange(entryID: permanent.id), as: .user)

        let trash = try await commands.execute(ListTrash(), as: .user)
        #expect(trash.map(\.readableName) == ["Project ORG “Organaiser”"])
        #expect(trash.first?.taskCount == 1)
        _ = try await commands.execute(RestoreFromTrash(item: project.id), as: .user)
        let details = try await commands.execute(GetProject(projectKey: "ORG"), as: .user)
        #expect(details.tasks.map(\.key.description) == ["ORG-1"])
    }

    @Test func aTaskCannotLeaveTrashByUndoWhileItsProjectIsInTrash() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Design", projectKey: "ORG"), as: .user)
        _ = try await commands.execute(DeleteTask(task: "ORG-1"), as: .user)
        let taskDeletion = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        _ = try await commands.execute(DeleteProject(projectKey: "ORG"), as: .user)

        await #expect(throws: CommandError.cannotUndo(
            "This change can no longer be undone: Task ORG-1 would leave Trash while its Project ORG is in Trash.")) {
            try await commands.execute(UndoChange(entryID: taskDeletion.id), as: .user)
        }
    }
}
