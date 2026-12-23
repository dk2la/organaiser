import Foundation
import OrganaiserCore
import Testing

struct TaskPriorityTests {
    @Test func aNewTaskHasNoPriority() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).task.priority == nil)
    }

    @Test(arguments: [Priority.low, .medium, .high, .urgent])
    func theUserSetsAPriorityAndTheBoardShowsIt(priority: Priority) async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        try await commands.execute(SetTaskPriority(task: "T-1", priority: priority), as: .user)

        let board = try await commands.execute(ListTasks(.board()), as: .user)
        #expect(board.groups[0].tasks.first?.priority == priority)
    }

    @Test func settingNoPriorityRemovesIt() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        try await commands.execute(SetTaskPriority(task: "T-1", priority: .high), as: .user)

        try await commands.execute(SetTaskPriority(task: "T-1", priority: nil), as: .user)

        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).task.priority == nil)
    }

    @Test func aPriorityChangeIsLoggedAndCanBeUndone() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        try await commands.execute(SetTaskPriority(task: "T-1", priority: .low), as: .user)

        try await commands.execute(SetTaskPriority(task: "T-1", priority: .high), as: .agent(name: nil))

        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.commandName == "set_task_priority")
        #expect(entry.actor == .agent(name: nil))
        #expect(entry.arguments == #"{"priority":"high","task":"T-1"}"#)
        try await commands.execute(UndoChange(entryID: entry.id), as: .user)
        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).task.priority == .low)
    }
}
