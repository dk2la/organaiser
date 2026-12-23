import Foundation
import OrganaiserCore
import Testing

/// Changing the Status category of a Status, and what closes a Task: Completed and Canceled.
struct StatusCategoryTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func aStatusGoesToTheEndOfItsNewCategory() async throws {
        let commands = makeCommandLayer()
        let review = try await commands.execute(CreateStatus(name: "Review", category: .started), as: .user)

        let changed = try await commands.execute(
            SetStatusCategory(statusID: review.id, category: .unstarted), as: .agent(name: "Claude"))

        #expect(changed.category == .unstarted)
        let names = try await commands.execute(ListStatuses(), as: .user).map(\.name)
        #expect(names == ["Backlog", "To Do", "Review", "In Progress", "Done", "Canceled"])
        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.actor == .agent(name: "Claude"))
        #expect(entry.summary == "Changed the category of Status “Review” to Unstarted")
    }

    @Test func theOnlyStatusInACategoryKeepsIt() async throws {
        let commands = makeCommandLayer()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(
                SetStatusCategory(statusID: Status.toDo.id, category: .started), as: .user)
        }

        #expect(error == .onlyStatusInCategory(name: "To Do", category: .unstarted))
    }

    @Test func theSameCategoryChangesNothing() async throws {
        let commands = makeCommandLayer()

        _ = try await commands.execute(SetStatusCategory(statusID: Status.toDo.id, category: .unstarted), as: .user)

        #expect(try await commands.execute(ListActivityLog(), as: .user).isEmpty)
    }

    @Test func tasksOfAStatusThatBecomesCompletedAreCompletedNowAndUndoReopensThem() async throws {
        let commands = makeCommandLayer(now: Self.now)
        let review = try await commands.execute(CreateStatus(name: "Review", category: .started), as: .user)
        let task = try await commands.execute(CreateTask(title: "Ship", statusID: review.id), as: .user)

        _ = try await commands.execute(SetStatusCategory(statusID: review.id, category: .completed), as: .user)

        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).task.doneAt == Self.now)
        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.summary == "Changed the category of Status “Review” to Completed")
        try await commands.execute(UndoChange(entryID: entry.id), as: .user)
        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).task == task)
    }

    // MARK: Canceling

    @Test func cancelingATaskRecordsWhenWithoutCompletingIt() async throws {
        let commands = makeCommandLayer(now: Self.now)
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        let canceled = try await commands.execute(MoveTask(task: "T-1", statusID: Status.canceled.id), as: .user)

        #expect(canceled.canceledAt == Self.now)
        #expect(canceled.doneAt == nil)
        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.summary == "Moved Task T-1 “Buy milk”")
    }

    @Test func completingACanceledTaskAndReopeningItClearTheOtherTimes() async throws {
        let commands = makeCommandLayer(now: Self.now)
        let created = try await commands.execute(
            CreateTask(title: "Buy milk", statusID: Status.canceled.id), as: .user)
        #expect(created.canceledAt == Self.now)

        let done = try await commands.execute(MoveTask(task: "T-1", statusID: Status.done.id), as: .user)
        #expect(done.doneAt == Self.now)
        #expect(done.canceledAt == nil)

        _ = try await commands.execute(MoveTask(task: "T-1", statusID: Status.canceled.id), as: .user)
        let reopened = try await commands.execute(MoveTask(task: "T-1", statusID: Status.toDo.id), as: .user)
        #expect(reopened.doneAt == nil)
        #expect(reopened.canceledAt == nil)
    }

    @Test func movingBetweenTwoCompletedStatusesKeepsTheCompletionTime() async throws {
        let clock = FixedWallClock(now: Self.now)
        let commands = CommandLayer(store: InMemoryTrackerStore(), clock: clock)
        let released = try await commands.execute(CreateStatus(name: "Released", category: .completed), as: .user)
        _ = try await commands.execute(CreateTask(title: "Ship", statusID: Status.done.id), as: .user)
        clock.advance(by: 3600)

        let moved = try await commands.execute(MoveTask(task: "T-1", statusID: released.id), as: .user)

        #expect(moved.doneAt == Self.now)
    }

    @Test func theCanceledColumnShowsOnlyTheLastSevenDays() async throws {
        let clock = FixedWallClock(now: Self.now)
        let commands = CommandLayer(store: InMemoryTrackerStore(), clock: clock)
        _ = try await commands.execute(CreateTask(title: "Old idea", statusID: Status.canceled.id), as: .user)
        clock.advance(by: 7 * 24 * 3600 + 1)
        _ = try await commands.execute(CreateTask(title: "New idea", statusID: Status.canceled.id), as: .user)

        let column = try #require(try await commands.execute(ListTasks(.board()), as: .user).column(Status.canceled.id))

        #expect(column.tasks.map(\.title) == ["New idea"])
        #expect(column.hiddenClosedCount == 1)
    }
}
