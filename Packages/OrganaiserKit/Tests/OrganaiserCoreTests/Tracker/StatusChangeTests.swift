import Foundation
import OrganaiserCore
import Testing

/// Renaming, reordering and deleting Statuses.
struct StatusChangeTests {
    // MARK: Rename

    @Test func aRenamedStatusKeepsItsCategory() async throws {
        let commands = makeCommandLayer()

        _ = try await commands.execute(RenameStatus(statusID: Status.backlog.id, name: "Inbox"), as: .user)
        _ = try await commands.execute(RenameStatus(statusID: Status.done.id, name: "Shipped"), as: .user)
        _ = try await commands.execute(RenameStatus(statusID: Status.toDo.id, name: "Next"), as: .user)

        let statuses = try await commands.execute(ListStatuses(), as: .user)
        #expect(statuses.map(\.name) == ["Inbox", "Next", "In Progress", "Shipped", "Canceled"])
        #expect(statuses.map(\.category) == [.backlog, .unstarted, .started, .completed, .canceled])
    }

    @Test func aStatusCanKeepItsNameInAnotherCase() async throws {
        let commands = makeCommandLayer()

        let renamed = try await commands.execute(RenameStatus(statusID: Status.toDo.id, name: "To do"), as: .user)

        #expect(renamed.name == "To do")
    }

    @Test func aRenameToAnotherStatusNameIsRejected() async throws {
        let commands = makeCommandLayer()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(RenameStatus(statusID: Status.toDo.id, name: "done"), as: .user)
        }

        #expect(error?.field == "name")
    }

    @Test func renamingAnUnknownStatusIsRejected() async throws {
        let commands = makeCommandLayer()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(RenameStatus(statusID: UUID(), name: "Later"), as: .user)
        }

        #expect(error?.field == "statusID")
    }

    @Test func aRenameIsLoggedAndCanBeUndone() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(RenameStatus(statusID: Status.toDo.id, name: "Next"), as: .agent(name: "Claude"))
        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.commandName == "rename_status")
        #expect(entry.actor == .agent(name: "Claude"))
        #expect(entry.summary == "Changed Status “Next”")

        try await commands.execute(UndoChange(entryID: entry.id), as: .user)

        #expect(try await commands.execute(ListStatuses(), as: .user) == Status.defaults)
    }

    // MARK: Reorder

    @Test func aStatusMovesToAnotherPlaceInItsCategory() async throws {
        let commands = makeCommandLayer()
        let review = try await commands.execute(CreateStatus(name: "Review", category: .started), as: .user)

        _ = try await commands.execute(MoveStatus(statusID: review.id, position: 0), as: .user)

        let board = try await commands.execute(ListTasks(.board()), as: .user)
        #expect(board.groups.map(\.name) == ["Backlog", "To Do", "Review", "In Progress", "Done", "Canceled"])
    }

    @Test(arguments: [-1, 2])
    func aStatusCannotLeaveItsCategoryByMoving(position: Int) async throws {
        let commands = makeCommandLayer()
        let review = try await commands.execute(CreateStatus(name: "Review", category: .started), as: .user)

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(MoveStatus(statusID: review.id, position: position), as: .user)
        }

        #expect(error?.field == "position")
    }

    @Test func aReorderIsLoggedAndCanBeUndone() async throws {
        let commands = makeCommandLayer()
        let review = try await commands.execute(CreateStatus(name: "Review", category: .started), as: .user)
        let before = try await commands.execute(ListStatuses(), as: .user)
        _ = try await commands.execute(MoveStatus(statusID: review.id, position: 0), as: .user)
        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.commandName == "move_status")
        #expect(entry.actor == .user)
        #expect(entry.summary == "Moved Status “Review”")

        try await commands.execute(UndoChange(entryID: entry.id), as: .user)

        #expect(try await commands.execute(ListStatuses(), as: .user) == before)
        let undo = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(undo.summary == "Undo: reordered Statuses")
    }

    @Test func movingAStatusToItsOwnPlaceChangesNothing() async throws {
        let commands = makeCommandLayer()

        _ = try await commands.execute(MoveStatus(statusID: Status.done.id, position: 0), as: .user)

        #expect(try await commands.execute(ListActivityLog(), as: .user).isEmpty)
    }

    // MARK: Delete

    @Test(arguments: Status.defaults)
    func theOnlyStatusInACategoryCannotBeDeleted(status: Status) async throws {
        let commands = makeCommandLayer()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(DeleteStatus(statusID: status.id), as: .user)
        }

        #expect(error == .onlyStatusInCategory(name: status.name, category: status.category))
        #expect(try await commands.execute(ListStatuses(), as: .user).count == 5)
    }

    @Test func deletingAStatusMovesItsTasksToTheFirstRemainingOneOfItsCategory() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateStatus(name: "Review", category: .started), as: .user)
        _ = try await commands.execute(CreateStatus(name: "Testing", category: .started), as: .user)
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Call Anna", statusID: Status.inProgress.id), as: .user)

        try await commands.execute(DeleteStatus(statusID: Status.inProgress.id), as: .user)

        let board = try await commands.execute(ListTasks(.board()), as: .user)
        #expect(board.groups.map(\.name) == ["Backlog", "To Do", "Review", "Testing", "Done", "Canceled"])
        #expect(board.groups.map { $0.tasks.map(\.title) } == [["Buy milk"], [], ["Call Anna"], [], [], []])
    }

    @Test func tasksOfADeletedCompletedStatusStayCompleted() async throws {
        let commands = makeCommandLayer()
        let released = try await commands.execute(CreateStatus(name: "Released", category: .completed), as: .user)
        let task = try await commands.execute(CreateTask(title: "Ship", statusID: released.id), as: .user)

        try await commands.execute(DeleteStatus(statusID: released.id), as: .user)

        let details = try await commands.execute(GetTask(task: "T-1"), as: .user)
        #expect(details.status == Status.done)
        #expect(details.task.doneAt == task.doneAt)
    }

    @Test func deletingAnUnknownStatusIsRejected() async throws {
        let commands = makeCommandLayer()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(DeleteStatus(statusID: UUID()), as: .user)
        }

        #expect(error?.field == "statusID")
    }

    @Test func undoingADeletionRestoresTheStatusAndPutsItsTasksBack() async throws {
        let commands = makeCommandLayer()
        let review = try await commands.execute(CreateStatus(name: "Review", category: .started), as: .user)
        _ = try await commands.execute(CreateTask(title: "Buy milk", statusID: Status.inProgress.id), as: .user)
        try await commands.execute(DeleteStatus(statusID: Status.inProgress.id), as: .agent(name: "Claude"))
        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.commandName == "delete_status")
        #expect(entry.actor == .agent(name: "Claude"))
        #expect(entry.summary == "Removed Status “In Progress”, Moved Task T-1 “Buy milk”")

        try await commands.execute(UndoChange(entryID: entry.id), as: .user)

        let names = try await commands.execute(ListStatuses(), as: .user).map(\.name)
        #expect(names == ["Backlog", "To Do", "In Progress", "Review", "Done", "Canceled"])
        let board = try await commands.execute(ListTasks(.board()), as: .user)
        #expect(board.column(Status.inProgress.id)?.tasks.map(\.title) == ["Buy milk"])
        #expect(board.column(review.id)?.tasks.isEmpty == true)
    }

    // MARK: New Tasks

    @Test func newTasksLandInTheFirstBacklogStatus() async throws {
        let commands = makeCommandLayer()
        let inbox = try await commands.execute(
            CreateStatus(name: "Inbox", category: .backlog, position: 0), as: .user)

        let task = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        #expect(task.statusID == inbox.id)
        let board = try await commands.execute(ListTasks(.board()), as: .user)
        #expect(board.groups.first?.name == "Inbox")
        #expect(board.groups.first?.id == board.column(inbox.id)?.id)
    }

    @Test func statusChangesSurviveARestart() async throws {
        let store = InMemoryTrackerStore()
        let first = makeCommandLayer(store: store)
        _ = try await first.execute(CreateStatus(name: "Review", category: .started), as: .user)
        _ = try await first.execute(RenameStatus(statusID: Status.toDo.id, name: "Next"), as: .user)
        try await first.execute(DeleteStatus(statusID: Status.inProgress.id), as: .user)

        let names = try await makeCommandLayer(store: store).execute(ListStatuses(), as: .user).map(\.name)

        #expect(names == ["Backlog", "Next", "Review", "Done", "Canceled"])
    }
}
