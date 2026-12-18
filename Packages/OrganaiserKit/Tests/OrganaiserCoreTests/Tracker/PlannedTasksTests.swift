import Foundation
import OrganaiserCore
import Testing

/// `list_planned_tasks`: the Tasks planned for each coming day, as the morning notification lists them.
struct PlannedTasksTests {
    /// 2026-12-17 12:00 in Moscow.
    static let now = Date(timeIntervalSince1970: 1_797_498_000)
    let today = Day(year: 2026, month: 12, day: 17)

    @Test func plannedTasksAreGroupedByDayFromTodayOn() async throws {
        let commands = makeCommandLayer(now: Self.now)
        for title in ["Yesterday's", "Report", "Call Anna", "Slides"] {
            _ = try await commands.execute(CreateTask(title: title), as: .user)
        }
        try await commands.execute(SetTaskPlannedDate(task: "T-1", plannedDate: today.adding(days: -1)), as: .user)
        try await commands.execute(SetTaskPlannedDate(task: "T-2", plannedDate: today), as: .user)
        try await commands.execute(SetTaskPlannedDate(task: "T-3", plannedDate: today.adding(days: 2)), as: .user)
        try await commands.execute(SetTaskPlannedDate(task: "T-4", plannedDate: today), as: .user)

        let planned = try await commands.execute(ListPlannedTasks(), as: .user)

        #expect(planned.map(\.day) == [today, today.adding(days: 2)])
        #expect(planned.map { $0.tasks.map(\.key.description) } == [["T-2", "T-4"], ["T-3"]])
    }

    @Test func doneTasksAreLeftOut() async throws {
        let commands = makeCommandLayer(now: Self.now)
        _ = try await commands.execute(CreateTask(title: "Report"), as: .user)
        try await commands.execute(SetTaskPlannedDate(task: "T-1", plannedDate: today), as: .user)
        let done = try #require(try await commands.execute(ListStatuses(), as: .user).last)

        try await commands.execute(MoveTask(task: "T-1", statusID: done.id), as: .user)

        #expect(try await commands.execute(ListPlannedTasks(), as: .user).isEmpty)
    }

    @Test func listingCanStartFromAnotherDay() async throws {
        let commands = makeCommandLayer(now: Self.now)
        _ = try await commands.execute(CreateTask(title: "Report"), as: .user)
        try await commands.execute(SetTaskPlannedDate(task: "T-1", plannedDate: today), as: .user)

        let planned = try await commands.execute(ListPlannedTasks(from: today.adding(days: 1)), as: .user)

        #expect(planned.isEmpty)
    }
}
