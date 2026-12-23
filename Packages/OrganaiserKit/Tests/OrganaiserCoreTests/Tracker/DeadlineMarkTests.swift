import Foundation
import OrganaiserCore
import Testing

/// Overdue and soon-due Tasks on the board. "Today" is Monday 14 December 2026 in Moscow;
/// "Deadline soon" means the Deadline is today or within the next 2 days.
struct DeadlineMarkTests {
    let today = Day(year: 2026, month: 12, day: 14)

    private func board(withDeadline deadline: Day?, now: Date = day(0, hour: 10)) async throws -> (ViewResult, Task) {
        let commands = makeCommandLayer(now: now)
        _ = try await commands.execute(CreateTask(title: "File taxes"), as: .user)
        try await commands.execute(SetTaskDeadline(task: "T-1", deadline: deadline), as: .user)
        let board = try await commands.execute(ListTasks(.board()), as: .user)
        return (board, try #require(board.groups[0].tasks.first))
    }

    @Test func theBoardKnowsTodayFromTheClock() async throws {
        let (board, _) = try await board(withDeadline: nil)

        #expect(board.today == today)
    }

    @Test func todayFollowsTheUsersTimeZoneNotUTC() async throws {
        // 01:00 on 15 December in Moscow is still 14 December in UTC.
        let (board, _) = try await board(withDeadline: nil, now: day(1, hour: 1))

        #expect(board.today == Day(year: 2026, month: 12, day: 15))
    }

    @Test(arguments: [
        (Day(year: 2026, month: 12, day: 13), DeadlineMark?.some(.overdue)),
        (Day(year: 2026, month: 11, day: 30), .overdue),
        (Day(year: 2026, month: 12, day: 14), .deadlineSoon),
        (Day(year: 2026, month: 12, day: 16), .deadlineSoon),
        (Day(year: 2026, month: 12, day: 17), nil)
    ])
    func aTaskIsMarkedByItsDeadline(deadline: Day, expected: DeadlineMark?) async throws {
        let (board, task) = try await board(withDeadline: deadline)

        #expect(board.deadlineMark(for: task) == expected)
    }

    @Test func aTaskWithoutADeadlineIsNotMarked() async throws {
        let (board, task) = try await board(withDeadline: nil)

        #expect(board.deadlineMark(for: task) == nil)
    }

    @Test(arguments: [Status.done, Status.canceled])
    func aCompletedOrCanceledTaskIsNeverMarked(closed: Status) async throws {
        let commands = makeCommandLayer(now: day(0, hour: 10))
        _ = try await commands.execute(CreateTask(title: "File taxes"), as: .user)
        let lastWeek = Day(year: 2026, month: 12, day: 7)
        try await commands.execute(SetTaskDeadline(task: "T-1", deadline: lastWeek), as: .user)

        try await commands.execute(MoveTask(task: "T-1", statusID: closed.id), as: .user)

        let board = try await commands.execute(ListTasks(.board()), as: .user)
        let task = try #require(board.column(closed.id)?.tasks.first)
        #expect(board.deadlineMark(for: task) == nil)
    }

    @Test func aTaskBecomesOverdueWhenTheDayPasses() async throws {
        let clock = FixedWallClock(now: day(0, hour: 10))
        let commands = CommandLayer(store: InMemoryTrackerStore(), calendar: InMemoryCalendarStore(), clock: clock)
        _ = try await commands.execute(CreateTask(title: "File taxes"), as: .user)
        try await commands.execute(SetTaskDeadline(task: "T-1", deadline: today), as: .user)

        clock.advance(by: 24 * 3600)

        let board = try await commands.execute(ListTasks(.board()), as: .user)
        #expect(board.deadlineMark(for: board.groups[0].tasks[0]) == .overdue)
    }
}
