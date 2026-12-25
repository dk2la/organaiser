import Foundation
import OrganaiserCore
import Testing

/// The Done column shows only Tasks completed in the last 7 days; older ones stay in the data.
struct DoneColumnTests {
    static let done = Status.done.id
    static let day: TimeInterval = 24 * 60 * 60

    @Test func aTaskCompletedSevenDaysAgoIsStillShown() async throws {
        let clock = FixedWallClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let commands = CommandLayer(store: InMemoryTrackerStore(), calendar: InMemoryCalendarStore(), clock: clock)
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        _ = try await commands.execute(MoveTask(task: "T-1", statusID: Self.done), as: .user)

        clock.advance(by: 7 * Self.day)

        let board = try await commands.execute(ListTasks(.board()), as: .user)
        #expect(board.column(Self.done)?.tasks.map(\.title) == ["Buy milk"])
    }

    @Test func aTaskCompletedMoreThanSevenDaysAgoIsHiddenButKept() async throws {
        let clock = FixedWallClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let commands = CommandLayer(store: InMemoryTrackerStore(), calendar: InMemoryCalendarStore(), clock: clock)
        _ = try await commands.execute(CreateTask(title: "Old"), as: .user)
        _ = try await commands.execute(MoveTask(task: "T-1", statusID: Self.done), as: .user)
        clock.advance(by: 3 * Self.day)
        _ = try await commands.execute(CreateTask(title: "Recent"), as: .user)
        _ = try await commands.execute(MoveTask(task: "T-2", statusID: Self.done), as: .user)

        clock.advance(by: 4 * Self.day + 1)

        let board = try await commands.execute(ListTasks(.board()), as: .user)
        #expect(board.column(Self.done)?.tasks.map(\.title) == ["Recent"])
        #expect(board.column(Self.done)?.hiddenClosedCount == 1)
        // Still in the data: moving it back by key works.
        let reopened = try await commands.execute(MoveTask(task: "T-1", statusID: Status.toDo.id), as: .user)
        #expect(reopened.title == "Old")
    }

    @Test func doneShowsTheMostRecentlyCompletedFirst() async throws {
        let clock = FixedWallClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let commands = CommandLayer(store: InMemoryTrackerStore(), calendar: InMemoryCalendarStore(), clock: clock)
        _ = try await commands.execute(CreateTask(title: "First"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Second"), as: .user)
        _ = try await commands.execute(MoveTask(task: "T-2", statusID: Self.done), as: .user)
        clock.advance(by: 60)
        _ = try await commands.execute(MoveTask(task: "T-1", statusID: Self.done), as: .user)

        let board = try await commands.execute(ListTasks(.board()), as: .user)
        #expect(board.column(Self.done)?.tasks.map(\.title) == ["First", "Second"])
    }
}
