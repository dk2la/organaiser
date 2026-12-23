import Foundation
import OrganaiserCore
import Testing

struct PlannedDateTests {
    let friday = Day(year: 2027, month: 1, day: 8)

    @Test func theUserPlansATaskForADay() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Write the report"), as: .user)

        try await commands.execute(SetTaskPlannedDate(task: "T-1", plannedDate: friday), as: .user)

        let task = try await commands.execute(GetTask(task: "T-1"), as: .user).task
        #expect(task.plannedDate == friday)
    }

    @Test func clearingThePlannedDate() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Write the report"), as: .user)
        try await commands.execute(SetTaskPlannedDate(task: "T-1", plannedDate: friday), as: .user)

        try await commands.execute(SetTaskPlannedDate(task: "T-1", plannedDate: nil), as: .user)

        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).task.plannedDate == nil)
    }

    @Test func thePlannedDateIsOnTheBoardCard() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Write the report"), as: .user)
        try await commands.execute(SetTaskPlannedDate(task: "T-1", plannedDate: friday), as: .user)

        let board = try await commands.execute(ListTasks(.board()), as: .user)

        #expect(board.groups.flatMap(\.tasks).first?.plannedDate == friday)
    }

    @Test func anImpossibleDayIsRefused() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Write the report"), as: .user)

        await #expect(
            throws: CommandError.validation(field: "plannedDate", message: "2027-02-30 is not a valid day.")
        ) {
            let impossible = Day(year: 2027, month: 2, day: 30)
            try await commands.execute(SetTaskPlannedDate(task: "T-1", plannedDate: impossible), as: .user)
        }
    }

    @Test func aPlannedDateIsLoggedWithItsActorAndCanBeUndone() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Write the report"), as: .user)

        try await commands.execute(
            SetTaskPlannedDate(task: "T-1", plannedDate: friday), as: .agent(name: "Claude"))

        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.commandName == "set_task_planned_date")
        #expect(entry.actor == .agent(name: "Claude"))
        #expect(entry.arguments == #"{"plannedDate":"2027-01-08","task":"T-1"}"#)
        try await commands.execute(UndoChange(entryID: entry.id), as: .user)
        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).task.plannedDate == nil)
    }

    @Test func aPlannedDateSurvivesARestart() async throws {
        let store = InMemoryTrackerStore()
        let commands = makeCommandLayer(store: store)
        _ = try await commands.execute(CreateTask(title: "Write the report"), as: .user)
        try await commands.execute(SetTaskPlannedDate(task: "T-1", plannedDate: friday), as: .user)

        let restarted = makeCommandLayer(store: store)

        #expect(try await restarted.execute(GetTask(task: "T-1"), as: .user).task.plannedDate == friday)
    }
}
