import Foundation
import OrganaiserCore
import Testing

struct MoveTaskTests {
    static let toDo = Status.defaults[1].id
    static let inProgress = Status.defaults[2].id
    static let done = Status.defaults[4].id

    @Test func aTaskMovesToAnotherStatus() async throws {
        let commands = makeCommandLayer()
        let task = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        try await commands.execute(MoveTask(task: "T-1", statusID: Self.inProgress), as: .user)

        let board = try await commands.execute(ListBoard(), as: .user)
        #expect(board.column(Self.inProgress)?.tasks.map(\.id) == [task.id])
        #expect(board.column(Status.defaults[0].id)?.tasks.isEmpty == true)
    }

    @Test func movingIntoDoneRecordsTheCompletionTime() async throws {
        let commands = makeCommandLayer(now: Self.now)
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        let moved = try await commands.execute(MoveTask(task: "t-1", statusID: Self.done), as: .user)

        #expect(moved.doneAt == Self.now)
        let board = try await commands.execute(ListBoard(), as: .user)
        #expect(board.column(Self.done)?.tasks.first?.doneAt == Self.now)
    }

    @Test func movingOutOfDoneClearsTheCompletionTime() async throws {
        let commands = makeCommandLayer(now: Self.now)
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        _ = try await commands.execute(MoveTask(task: "T-1", statusID: Self.done), as: .user)

        let moved = try await commands.execute(MoveTask(task: "T-1", statusID: Self.toDo), as: .user)

        #expect(moved.doneAt == nil)
    }

    static let now = Date(timeIntervalSince1970: 1_800_000_000)
}

extension Board {
    func column(_ statusID: Status.ID) -> BoardColumn? {
        columns.first { $0.status.id == statusID }
    }
}
