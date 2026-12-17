import Foundation
import OrganaiserCore
import Testing

struct TaskDeadlineTests {
    let newYearsEve = Day(year: 2026, month: 12, day: 31)

    @Test func theUserSetsADeadlineDay() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "File taxes"), as: .user)

        try await commands.execute(SetTaskDeadline(task: "T-1", deadline: newYearsEve), as: .user)

        let task = try await commands.execute(GetTask(task: "T-1"), as: .user).task
        #expect(task.deadline == newYearsEve)
        #expect(task.deadline?.description == "2026-12-31")
    }

    @Test func removingTheDeadline() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "File taxes"), as: .user)
        try await commands.execute(SetTaskDeadline(task: "T-1", deadline: newYearsEve), as: .user)

        try await commands.execute(SetTaskDeadline(task: "T-1", deadline: nil), as: .user)

        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).task.deadline == nil)
    }

    @Test func anImpossibleDayIsRefused() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "File taxes"), as: .user)

        await #expect(throws: CommandError.validation(field: "deadline", message: "2026-02-30 is not a valid day.")) {
            let impossible = Day(year: 2026, month: 2, day: 30)
            try await commands.execute(SetTaskDeadline(task: "T-1", deadline: impossible), as: .user)
        }
    }

    @Test func aDeadlineIsLoggedAsADayAndCanBeUndone() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "File taxes"), as: .user)

        try await commands.execute(
            SetTaskDeadline(task: "T-1", deadline: Day(year: 2027, month: 1, day: 5)), as: .agent(name: "Claude"))

        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.commandName == "set_task_deadline")
        #expect(entry.actor == .agent(name: "Claude"))
        #expect(entry.arguments == #"{"deadline":"2027-01-05","task":"T-1"}"#)
        try await commands.execute(UndoChange(entryID: entry.id), as: .user)
        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).task.deadline == nil)
    }

    @Test func aDeadlineSurvivesARestart() async throws {
        let store = InMemoryTrackerStore()
        let commands = makeCommandLayer(store: store)
        _ = try await commands.execute(CreateTask(title: "File taxes"), as: .user)
        try await commands.execute(SetTaskDeadline(task: "T-1", deadline: Day(year: 2027, month: 1, day: 5)), as: .user)

        let restarted = makeCommandLayer(store: store)

        let task = try await restarted.execute(GetTask(task: "T-1"), as: .user).task
        #expect(task.deadline == Day(year: 2027, month: 1, day: 5))
    }
}
