import Foundation
import OrganaiserCore
import Testing

struct MoveTaskTests {
    @Test func aTaskMovesToAnotherStatusAndBack() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        let inProgress = Status.defaults[2]

        try await commands.execute(MoveTask(task: "T-1", statusID: inProgress.id), as: .user)

        let details = try await commands.execute(GetTask(task: "T-1"), as: .user)
        #expect(details.status.name == "In Progress")
        let board = try await commands.execute(ListBoard(), as: .user)
        #expect(board.columns[2].tasks.map(\.title) == ["Buy milk"])
        #expect(board.columns[0].tasks.isEmpty)
    }

    @Test func anUnknownStatusIsNotFound() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        await #expect(throws: CommandError.notFound("The Status")) {
            try await commands.execute(MoveTask(task: "T-1", statusID: UUID()), as: .user)
        }
    }

    @Test func aMoveIsLoggedAndCanBeUndone() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        try await commands.execute(MoveTask(task: "T-1", statusID: Status.defaults[1].id), as: .agent(name: "Claude"))

        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.commandName == "move_task")
        #expect(entry.actor == .agent(name: "Claude"))
        try await commands.execute(UndoChange(entryID: entry.id), as: .user)
        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).status.name == "Backlog")
    }
}
