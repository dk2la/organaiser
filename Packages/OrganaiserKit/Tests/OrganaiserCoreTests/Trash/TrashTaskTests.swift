import Foundation
import OrganaiserCore
import Testing

struct TrashTaskTests {
    @Test func deletingATaskMovesItToTrashAndOffTheBoard() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Call mum"), as: .user)

        let deleted = try await commands.execute(DeleteTask(task: "t-1"), as: .user)

        #expect(deleted.key.description == "T-1")
        let board = try await commands.execute(ListBoard(), as: .user)
        #expect(board.columns.flatMap(\.tasks).map(\.title) == ["Call mum"])
        let trash = try await commands.execute(ListTrash(), as: .user)
        #expect(trash.map(\.title) == ["Buy milk"])
        #expect(trash.first?.kind == .task)
        #expect(trash.first?.key == "T-1")
    }

    @Test func aTaskInTrashCannotBeOpenedOrChanged() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        _ = try await commands.execute(DeleteTask(task: "T-1"), as: .user)

        await #expect(throws: CommandError.inTrash("Task T-1 “Buy milk”")) {
            try await commands.execute(GetTask(task: "T-1"), as: .user)
        }
        await #expect(throws: CommandError.inTrash("Task T-1 “Buy milk”")) {
            try await commands.execute(EditTask(task: "T-1", title: "Buy oat milk"), as: .user)
        }
        #expect(CommandError.inTrash("Task T-1 “Buy milk”").localizedDescription
            == "Task T-1 “Buy milk” is in Trash. Restore it from Trash first (restore_from_trash).")
    }

    @Test func aPlannedTaskInTrashIsNotPlannedAnyMore() async throws {
        let commands = makeCommandLayer()
        let task = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        let today = try await commands.execute(ListBoard(), as: .user).today
        _ = try await commands.execute(SetTaskPlannedDate(task: "T-1", plannedDate: today), as: .user)

        _ = try await commands.execute(DeleteTask(task: task.id.uuidString), as: .user)

        #expect(try await commands.execute(ListPlannedTasks(), as: .user).isEmpty)
    }

    @Test func restoringATaskPutsItBackOnTheBoardWhereItWas() async throws {
        let commands = makeCommandLayer()
        let task = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        let toDo = Status.defaults[1]
        _ = try await commands.execute(MoveTask(task: "T-1", statusID: toDo.id), as: .user)
        _ = try await commands.execute(DeleteTask(task: "T-1"), as: .user)

        let restored = try await commands.execute(RestoreFromTrash(item: task.id), as: .user)

        #expect(restored.readableName == "Task T-1 “Buy milk”")
        let board = try await commands.execute(ListBoard(), as: .user)
        #expect(board.columns.first { $0.status.id == toDo.id }?.tasks.map(\.key.description) == ["T-1"])
        #expect(try await commands.execute(ListTrash(), as: .user).isEmpty)
    }

    @Test func aTaskDeletedPermanentlyIsGoneAndItsKeyIsNotReused() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        let second = try await commands.execute(CreateTask(title: "Call mum"), as: .user)
        _ = try await commands.execute(DeleteTask(task: "T-2"), as: .user)

        _ = try await commands.execute(DeleteFromTrash(item: second.id), as: .user)
        let next = try await commands.execute(CreateTask(title: "Water plants"), as: .user)

        #expect(next.key.description == "T-3")
        #expect(try await commands.execute(ListTrash(), as: .user).isEmpty)
        await #expect(throws: CommandError.notFound("The Task “T-2”")) {
            try await commands.execute(GetTask(task: "T-2"), as: .user)
        }
    }

    @Test func theKeyOfATaskInTrashIsNotReused() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        _ = try await commands.execute(DeleteTask(task: "T-1"), as: .user)

        let next = try await commands.execute(CreateTask(title: "Call mum"), as: .user)

        #expect(next.key.description == "T-2")
    }

    @Test func onlyAnItemInTrashCanBeDeletedPermanentlyOrRestored() async throws {
        let commands = makeCommandLayer()
        let task = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        await #expect(throws: CommandError.validation(field: "item", message: "Task T-1 “Buy milk” is not in Trash.")) {
            try await commands.execute(DeleteFromTrash(item: task.id), as: .user)
        }
        await #expect(throws: CommandError.validation(field: "item", message: "Task T-1 “Buy milk” is not in Trash.")) {
            try await commands.execute(RestoreFromTrash(item: task.id), as: .user)
        }
        await #expect(throws: CommandError.notFound("The item in Trash")) {
            try await commands.execute(RestoreFromTrash(item: UUID()), as: .user)
        }
    }

    @Test func emptyingTrashDeletesEverythingInIt() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Call mum"), as: .user)
        _ = try await commands.execute(CreateNote(title: "Ideas"), as: .user)
        _ = try await commands.execute(DeleteTask(task: "T-1"), as: .user)
        let notes = try await commands.execute(ListNotes(), as: .user)
        _ = try await commands.execute(DeleteNote(note: try #require(notes.first).id), as: .user)

        let count = try await commands.execute(EmptyTrash(), as: .user)

        #expect(count == 2)
        #expect(try await commands.execute(ListTrash(), as: .user).isEmpty)
        let board = try await commands.execute(ListBoard(), as: .user)
        #expect(board.columns.flatMap(\.tasks).map(\.title) == ["Call mum"])
    }
}
