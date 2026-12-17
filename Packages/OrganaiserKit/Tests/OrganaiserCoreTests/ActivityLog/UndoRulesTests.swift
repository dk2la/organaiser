import Foundation
@testable import OrganaiserCore
import Testing

/// A stand-in for a later editing command (rename, move …): it changes a Task and
/// provides nothing for undo, as every real command will.
private struct RetitleTask: Command {
    static let name = "test_retitle_task"
    var taskID: UUID
    var title: String

    func execute(in context: inout CommandContext) throws(CommandError) {
        guard var task = context.state.tasks[taskID] else { throw .notFound("The Task") }
        task.title = title
        context.state.tasks[taskID] = task
    }
}

struct UndoRulesTests {
    private func latestEntry(_ commands: CommandLayer) async throws -> ActivityEntry {
        try #require(try await commands.execute(ListActivityLog(), as: .user).first)
    }

    private func taskTitles(_ commands: CommandLayer) async throws -> [String] {
        try await commands.execute(ListBoard(), as: .user).columns.flatMap(\.tasks).map(\.title)
    }

    @Test func anyCommandIsUndoneWithoutUndoCodeOfItsOwn() async throws {
        let commands = makeCommandLayer()
        let task = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        try await commands.execute(RetitleTask(taskID: task.id, title: "Buy oat milk"), as: .agent(name: nil))

        try await commands.execute(UndoChange(entryID: try await latestEntry(commands).id), as: .user)

        #expect(try await taskTitles(commands) == ["Buy milk"])
    }

    @Test func aChangeToAnItemThatChangedLaterCannotBeUndone() async throws {
        let commands = makeCommandLayer()
        let task = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        let creation = try await latestEntry(commands)
        try await commands.execute(RetitleTask(taskID: task.id, title: "Buy oat milk"), as: .user)

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(UndoChange(entryID: creation.id), as: .user)
        }

        guard case .cannotUndo = error else { Issue.record("Expected cannotUndo, got \(String(describing: error))"); return }
        #expect(error?.localizedDescription == "This change can no longer be undone: the Task was changed afterwards.")
        #expect(try await taskTitles(commands) == ["Buy oat milk"])
        #expect(try await commands.execute(ListActivityLog(), as: .user).count == 2)
    }

    @Test func aChangeCannotBeUndoneTwice() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        let creation = try await latestEntry(commands)
        try await commands.execute(UndoChange(entryID: creation.id), as: .user)

        await #expect(throws: CommandError.self) {
            try await commands.execute(UndoChange(entryID: creation.id), as: .user)
        }
    }

    @Test func undoingAnUndoBringsTheChangeBack() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        try await commands.execute(UndoChange(entryID: try await latestEntry(commands).id), as: .user)

        try await commands.execute(UndoChange(entryID: try await latestEntry(commands).id), as: .user)

        #expect(try await taskTitles(commands) == ["Buy milk"])
    }

    @Test func taskKeyNumbersAreNotReusedAfterAnUndo() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        try await commands.execute(UndoChange(entryID: try await latestEntry(commands).id), as: .user)

        let next = try await commands.execute(CreateTask(title: "Buy bread"), as: .user)

        #expect(next.key.description == "T-2")
    }

    @Test func anUnknownEntryIsNotFound() async throws {
        let commands = makeCommandLayer()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(UndoChange(entryID: UUID()), as: .user)
        }

        #expect(error == .notFound("The Activity log entry"))
    }

    @Test func anUndoSurvivesARestart() async throws {
        let store = InMemoryTrackerStore()
        let clock = FixedWallClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let commands = CommandLayer(store: store, clock: clock)
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        clock.advance(by: 60)
        try await commands.execute(UndoChange(entryID: try await latestEntry(commands).id), as: .user)

        let restarted = CommandLayer(store: store, clock: clock)

        #expect(try await taskTitles(restarted).isEmpty)
        #expect(try await restarted.execute(ListActivityLog(), as: .user).map(\.commandName) == ["undo_change", "create_task"])
    }
}
