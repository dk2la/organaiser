import Foundation
import OrganaiserCore
import Testing

struct UndoTests {
    @Test func undoingTheCreationOfATaskRemovesIt() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .agent(name: "Claude"))
        let created = try #require(try await commands.execute(ListActivityLog(), as: .user).first)

        try await commands.execute(UndoChange(entryID: created.id), as: .user)

        let board = try await commands.execute(ListTasks(.board()), as: .user)
        #expect(board.groups.flatMap(\.tasks).isEmpty)
    }

    @Test func theUndoIsItsOwnActivityLogEntry() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .agent(name: "Claude"))
        let created = try #require(try await commands.execute(ListActivityLog(), as: .user).first)

        try await commands.execute(UndoChange(entryID: created.id), as: .user)

        let log = try await commands.execute(ListActivityLog(), as: .user)
        #expect(log.map(\.commandName) == ["undo_change", "create_task"])
        #expect(log.first?.actor == .user)
        #expect(log.first?.arguments == #"{"entryID":"\#(created.id.uuidString)"}"#)
    }
}
