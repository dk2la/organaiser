import Foundation
import OrganaiserCore
import Testing

struct MoveTaskTests {
    static let toDo = Status.toDo.id
    static let inProgress = Status.inProgress.id
    static let done = Status.done.id

    @Test func aTaskMovesToAnotherStatus() async throws {
        let commands = makeCommandLayer()
        let task = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        try await commands.execute(MoveTask(task: "T-1", statusID: Self.inProgress), as: .user)

        let board = try await commands.execute(ListTasks(.board()), as: .user)
        #expect(board.column(Self.inProgress)?.tasks.map(\.id) == [task.id])
        #expect(board.column(Status.backlog.id)?.tasks.isEmpty == true)
    }

    @Test func movingIntoDoneRecordsTheCompletionTime() async throws {
        let commands = makeCommandLayer(now: Self.now)
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        let moved = try await commands.execute(MoveTask(task: "t-1", statusID: Self.done), as: .user)

        #expect(moved.doneAt == Self.now)
        let board = try await commands.execute(ListTasks(.board()), as: .user)
        #expect(board.column(Self.done)?.tasks.first?.doneAt == Self.now)
    }

    @Test func movingOutOfDoneClearsTheCompletionTime() async throws {
        let commands = makeCommandLayer(now: Self.now)
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        _ = try await commands.execute(MoveTask(task: "T-1", statusID: Self.done), as: .user)

        let moved = try await commands.execute(MoveTask(task: "T-1", statusID: Self.toDo), as: .user)

        #expect(moved.doneAt == nil)
    }

    @Test func aMoveIsLoggedWithItsActor() async throws {
        let commands = makeCommandLayer(now: Self.now)
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        _ = try await commands.execute(MoveTask(task: "T-1", statusID: Self.done), as: .agent(name: "Claude"))

        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.commandName == "move_task")
        #expect(entry.actor == .agent(name: "Claude"))
        #expect(entry.summary == "Moved Task T-1 “Buy milk”")
    }

    @Test func undoingAMoveIntoDoneReturnsTheTaskWithoutACompletionTime() async throws {
        let commands = makeCommandLayer(now: Self.now)
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        _ = try await commands.execute(MoveTask(task: "T-1", statusID: Self.inProgress), as: .user)
        _ = try await commands.execute(MoveTask(task: "T-1", statusID: Self.done), as: .user)
        let move = try #require(try await commands.execute(ListActivityLog(), as: .user).first)

        try await commands.execute(UndoChange(entryID: move.id), as: .user)

        let board = try await commands.execute(ListTasks(.board()), as: .user)
        let task = try #require(board.column(Self.inProgress)?.tasks.first)
        #expect(task.doneAt == nil)
        #expect(board.column(Self.done)?.tasks.isEmpty == true)
    }

    @Test func undoingAMoveOutOfDoneRestoresTheCompletionTime() async throws {
        let commands = makeCommandLayer(now: Self.now)
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        _ = try await commands.execute(MoveTask(task: "T-1", statusID: Self.done), as: .user)
        _ = try await commands.execute(MoveTask(task: "T-1", statusID: Self.toDo), as: .user)
        let move = try #require(try await commands.execute(ListActivityLog(), as: .user).first)

        try await commands.execute(UndoChange(entryID: move.id), as: .user)

        let board = try await commands.execute(ListTasks(.board()), as: .user)
        #expect(board.column(Self.done)?.tasks.first?.doneAt == Self.now)
    }

    @Test func movingToTheSameStatusChangesNothing() async throws {
        let commands = makeCommandLayer(now: Self.now)
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        _ = try await commands.execute(MoveTask(task: "T-1", statusID: Self.done), as: .user)

        _ = try await commands.execute(MoveTask(task: "T-1", statusID: Self.done), as: .user)

        let log = try await commands.execute(ListActivityLog(), as: .user)
        #expect(log.map(\.commandName) == ["move_task", "create_task"])
    }

    @Test func anUnknownTaskIsNotFound() async throws {
        let commands = makeCommandLayer()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(MoveTask(task: "T-9", statusID: Self.done), as: .user)
        }

        #expect(error?.localizedDescription == "The Task “T-9” was not found.")
    }

    @Test func anUnknownStatusIsRejected() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        let unknown = UUID()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(MoveTask(task: "T-1", statusID: unknown), as: .user)
        }

        guard case .validation(let field, _) = error else {
            Issue.record("Expected a validation error, got \(String(describing: error))")
            return
        }
        #expect(field == "statusID")
    }

    @Test func aMoveSurvivesARestart() async throws {
        let store = InMemoryTrackerStore()
        _ = try await makeCommandLayer(store: store, now: Self.now).execute(CreateTask(title: "Buy milk"), as: .user)
        _ = try await makeCommandLayer(store: store, now: Self.now)
            .execute(MoveTask(task: "T-1", statusID: Self.done), as: .user)

        let board = try await makeCommandLayer(store: store, now: Self.now).execute(ListTasks(.board()), as: .user)

        #expect(board.column(Self.done)?.tasks.first?.doneAt == Self.now)
    }

    static let now = Date(timeIntervalSince1970: 1_800_000_000)
}

extension ViewResult {
    func column(_ statusID: Status.ID) -> TaskGroup? {
        groups.first { status(of: $0)?.id == statusID }
    }
}
