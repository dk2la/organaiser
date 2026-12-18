import Foundation
import OrganaiserCore
import Testing

/// Renaming, reordering and deleting Statuses.
struct StatusChangeTests {
    static let backlog = Status.defaults[0].id
    static let toDo = Status.defaults[1].id
    static let inProgress = Status.defaults[2].id
    static let onHold = Status.defaults[3].id
    static let done = Status.defaults[4].id

    // MARK: Rename

    @Test func backlogAndDoneCanBeRenamedAndKeepTheirRoles() async throws {
        let commands = makeCommandLayer()

        _ = try await commands.execute(RenameStatus(statusID: Self.backlog, name: "Inbox"), as: .user)
        _ = try await commands.execute(RenameStatus(statusID: Self.done, name: "Shipped"), as: .user)
        _ = try await commands.execute(RenameStatus(statusID: Self.toDo, name: "Next"), as: .user)

        let statuses = try await commands.execute(ListStatuses(), as: .user)
        #expect(statuses.map(\.name) == ["Inbox", "Next", "In Progress", "On Hold", "Shipped"])
        #expect(statuses.first?.role == .backlog)
        #expect(statuses.last?.role == .done)
    }

    @Test func aStatusCanKeepItsNameInAnotherCase() async throws {
        let commands = makeCommandLayer()

        let renamed = try await commands.execute(RenameStatus(statusID: Self.toDo, name: "To do"), as: .user)

        #expect(renamed.name == "To do")
    }

    @Test func aRenameToAnotherStatusNameIsRejected() async throws {
        let commands = makeCommandLayer()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(RenameStatus(statusID: Self.toDo, name: "done"), as: .user)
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
        _ = try await commands.execute(RenameStatus(statusID: Self.toDo, name: "Next"), as: .agent(name: "Claude"))
        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.commandName == "rename_status")
        #expect(entry.actor == .agent(name: "Claude"))
        #expect(entry.summary == "Changed Status “Next”")

        try await commands.execute(UndoChange(entryID: entry.id), as: .user)

        #expect(try await commands.execute(ListStatuses(), as: .user) == Status.defaults)
    }

    // MARK: Reorder

    @Test func aStatusMovesToAnotherPlace() async throws {
        let commands = makeCommandLayer()

        _ = try await commands.execute(MoveStatus(statusID: Self.onHold, position: 1), as: .user)

        let board = try await commands.execute(ListBoard(), as: .user)
        #expect(board.columns.map(\.status.name) == ["Backlog", "On Hold", "To Do", "In Progress", "Done"])
    }

    @Test(arguments: [0, 4])
    func aStatusCannotMoveBeforeBacklogOrAfterDone(position: Int) async throws {
        let commands = makeCommandLayer()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(MoveStatus(statusID: Self.toDo, position: position), as: .user)
        }

        #expect(error?.field == "position")
    }

    @Test(arguments: [backlog, done])
    func backlogAndDoneCannotMove(statusID: Status.ID) async throws {
        let commands = makeCommandLayer()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(MoveStatus(statusID: statusID, position: 2), as: .user)
        }

        #expect(error?.field == "statusID")
    }

    @Test func aReorderIsLoggedAndCanBeUndone() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(MoveStatus(statusID: Self.onHold, position: 1), as: .user)
        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.commandName == "move_status")
        #expect(entry.actor == .user)
        #expect(entry.summary == "Moved Status “On Hold”")

        try await commands.execute(UndoChange(entryID: entry.id), as: .user)

        #expect(try await commands.execute(ListStatuses(), as: .user) == Status.defaults)
        let undo = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(undo.summary == "Undo: reordered Statuses")
    }

    @Test func movingAStatusToItsOwnPlaceChangesNothing() async throws {
        let commands = makeCommandLayer()

        _ = try await commands.execute(MoveStatus(statusID: Self.toDo, position: 1), as: .user)

        #expect(try await commands.execute(ListActivityLog(), as: .user).isEmpty)
    }

    // MARK: Delete

    @Test(arguments: [backlog, done])
    func backlogAndDoneCannotBeDeleted(statusID: Status.ID) async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(RenameStatus(statusID: Self.done, name: "Shipped"), as: .user)

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(DeleteStatus(statusID: statusID), as: .user)
        }

        guard case .protectedStatus(let name, let role) = error else {
            Issue.record("Expected a protected Status error, got \(String(describing: error))")
            return
        }
        #expect(role == (statusID == Self.backlog ? .backlog : .done))
        #expect(name == (statusID == Self.backlog ? "Backlog" : "Shipped"))
        #expect(error?.localizedDescription.contains("cannot be deleted") == true)
        #expect(try await commands.execute(ListStatuses(), as: .user).count == 5)
    }

    @Test func deletingAStatusMovesItsTasksToBacklog() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Call Anna"), as: .user)
        _ = try await commands.execute(MoveTask(task: "T-1", statusID: Self.inProgress), as: .user)

        try await commands.execute(DeleteStatus(statusID: Self.inProgress), as: .user)

        let board = try await commands.execute(ListBoard(), as: .user)
        #expect(board.columns.map(\.status.name) == ["Backlog", "To Do", "On Hold", "Done"])
        #expect(board.columns.first?.tasks.map(\.title) == ["Buy milk", "Call Anna"])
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
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        _ = try await commands.execute(MoveTask(task: "T-1", statusID: Self.inProgress), as: .user)
        try await commands.execute(DeleteStatus(statusID: Self.inProgress), as: .agent(name: "Claude"))
        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.commandName == "delete_status")
        #expect(entry.actor == .agent(name: "Claude"))
        #expect(entry.summary == "Removed Status “In Progress”, Moved Task T-1 “Buy milk”")

        try await commands.execute(UndoChange(entryID: entry.id), as: .user)

        #expect(try await commands.execute(ListStatuses(), as: .user) == Status.defaults)
        let board = try await commands.execute(ListBoard(), as: .user)
        #expect(board.column(Self.inProgress)?.tasks.map(\.title) == ["Buy milk"])
        #expect(board.column(Self.backlog)?.tasks.isEmpty == true)
    }

    // MARK: New Tasks

    @Test func newTasksStillLandInBacklogAfterStatusesAreRenamedOrReordered() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(RenameStatus(statusID: Self.backlog, name: "Inbox"), as: .user)
        _ = try await commands.execute(MoveStatus(statusID: Self.onHold, position: 1), as: .user)
        _ = try await commands.execute(CreateStatus(name: "Ideas", position: 1), as: .user)
        try await commands.execute(DeleteStatus(statusID: Self.toDo), as: .user)

        let task = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        #expect(task.statusID == Self.backlog)
        let board = try await commands.execute(ListBoard(), as: .user)
        #expect(board.columns.first?.status.name == "Inbox")
        #expect(board.columns.first?.tasks.map(\.title) == ["Buy milk"])
    }

    @Test func statusChangesSurviveARestart() async throws {
        let store = InMemoryTrackerStore()
        let first = makeCommandLayer(store: store)
        _ = try await first.execute(CreateStatus(name: "Review"), as: .user)
        _ = try await first.execute(RenameStatus(statusID: Self.toDo, name: "Next"), as: .user)
        try await first.execute(DeleteStatus(statusID: Self.onHold), as: .user)

        let names = try await makeCommandLayer(store: store).execute(ListStatuses(), as: .user).map(\.name)

        #expect(names == ["Backlog", "Next", "In Progress", "Review", "Done"])
    }
}
