import Foundation
import OrganaiserCore
import Testing

/// The Today list: `ViewQuery.today`. In `ViewTestbed` today is Monday 14 December 2026.
struct TodayViewTests {
    @Test func theGroupsAreOverdueDueTodayPlannedAndStarted() async throws {
        let bed = ViewTestbed()
        _ = try await bed.project("Work", "WORK")
        try await bed.task("Started", in: "WORK", category: .started)
        try await bed.task("Planned", planned: .december(14))
        try await bed.task("Due", in: "WORK", deadline: .december(14))
        try await bed.task("Overdue", deadline: .december(13))
        try await bed.task("Planned before", planned: .december(1))
        try await bed.task("Due tomorrow", deadline: .december(15), planned: .december(15))
        try await bed.task("Someday")

        let today = try await bed.view(.today())

        #expect(today.outline == [
            "Overdue: Overdue", "Due today: Due", "Planned for today: Planned, Planned before", "Started: Started"
        ])
        #expect(today.groups.map(\.value) == ["overdue", "dueToday", "planned", "started"])
        #expect(today.groups.allSatisfy { $0.property == .today })
        #expect(today.count == 5)
    }

    @Test func eachTaskIsInTheFirstGroupThatFits() async throws {
        let bed = ViewTestbed()
        try await bed.task("A", deadline: .december(1), planned: .december(14), category: .started)
        try await bed.task("B", deadline: .december(14), planned: .december(1), category: .started)
        try await bed.task("C", deadline: .december(15), planned: .december(14), category: .started)
        try await bed.task("D", deadline: .december(15), planned: .december(15), category: .started)

        #expect(try await bed.view(.today()).outline
            == ["Overdue: A", "Due today: B", "Planned for today: C", "Started: D"])
    }

    @Test func closedTasksAndThoseInTrashAreNotInIt() async throws {
        let bed = ViewTestbed()
        try await bed.task("Done", deadline: .december(1), category: .completed)
        try await bed.task("Canceled", planned: .december(14), category: .canceled)
        try await bed.task("Deleted", deadline: .december(14))
        _ = try await bed.commands.execute(DeleteTask(task: "T-3"), as: .user)

        let today = try await bed.view(.today())

        #expect(today.groups.isEmpty)
        #expect(today.count == 0)  // swiftlint:disable:this empty_count
        #expect(today.hiddenClosedCount == 0)
    }

    @Test func aGroupIsOrderedByPriorityThenManualOrder() async throws {
        let bed = ViewTestbed()
        try await bed.task("None", planned: .december(14))
        try await bed.task("High", priority: .high, planned: .december(14))
        try await bed.task("Low", priority: .low, planned: .december(14))
        try await bed.task("High too", priority: .high, planned: .december(1))
        try await bed.task("Urgent", priority: .urgent, planned: .december(1))
        #expect(try await bed.view(.today()).outline == ["Planned for today: Urgent, High, High too, Low, None"])

        try await bed.reorder(ReorderTasks(["T-4"], before: "T-2"))

        #expect(try await bed.view(.today()).outline == ["Planned for today: Urgent, High too, High, Low, None"])
    }

    @Test func itCanBeNarrowedAndUsedLikeAnyOtherProperty() async throws {
        let bed = ViewTestbed()
        _ = try await bed.project("Work", "WORK")
        try await bed.task("Report", in: "WORK", deadline: .december(14))
        try await bed.task("Milk", deadline: .december(14))
        try await bed.task("Someday", in: "WORK")

        #expect(try await bed.view(.today(.project("WORK"))).outline == ["Due today: Report"])
        #expect(try await bed.view(ViewQuery(filter: .project("WORK"), grouping: .today)).outline
            == ["Due today: Report", "Not in Today: Someday"])
        #expect(try await bed.titles(where: TaskCondition(.today, .hasNone)) == ["Someday"])
    }

    // MARK: The clock

    /// The groups at `moment` of a Task due and one planned on 14 December.
    private func groups(at moment: String, in timeZone: String, due: Day, planned: Day) async throws -> [String] {
        let clock = FixedWallClock(
            now: try Date(moment, strategy: .iso8601), timeZone: try #require(TimeZone(identifier: timeZone)))
        let commands = CommandLayer(store: InMemoryTrackerStore(), clock: clock)
        _ = try await commands.execute(CreateTask(title: "Due", deadline: due), as: .user)
        _ = try await commands.execute(CreateTask(title: "Planned", plannedDate: planned), as: .user)
        return try await commands.execute(ListTasks(.today()), as: .user).outline
    }

    @Test(arguments: [
        // Midnight, a week end (Sunday to Monday), and another time zone at the same moment.
        ("2026-12-13T23:59:59+03:00", "Europe/Moscow", []),
        ("2026-12-14T00:00:00+03:00", "Europe/Moscow", ["Due today: Due", "Planned for today: Planned"]),
        ("2026-12-14T00:00:00+03:00", "America/New_York", []),
        ("2026-12-14T23:59:59+03:00", "Europe/Moscow", ["Due today: Due", "Planned for today: Planned"]),
        ("2026-12-15T00:00:00+03:00", "Europe/Moscow", ["Overdue: Due", "Planned for today: Planned"]),
        // The end of a year.
        ("2027-01-01T00:00:00+03:00", "Europe/Moscow", ["Overdue: Due", "Planned for today: Planned"])
    ])
    func theDayChangesAtMidnight(moment: String, timeZone: String, groups expected: [String]) async throws {
        let day = Day.december(14)
        #expect(try await groups(at: moment, in: timeZone, due: day, planned: day) == expected)
    }

    /// New York: 8 March 2026 has 23 hours, 1 November 2026 has 25. In Beirut 29 March 2026 begins at 01:00.
    @Test(arguments: [
        ("2026-03-07T23:59:59-05:00", "America/New_York", "2026-03-08", false),
        ("2026-03-08T00:00:00-05:00", "America/New_York", "2026-03-08", true),
        ("2026-03-08T23:59:59-04:00", "America/New_York", "2026-03-08", true),
        ("2026-11-01T00:00:00-04:00", "America/New_York", "2026-11-01", true),
        ("2026-11-01T23:59:59-05:00", "America/New_York", "2026-11-01", true),
        ("2026-03-28T23:59:59+02:00", "Asia/Beirut", "2026-03-29", false),
        ("2026-03-29T01:00:00+03:00", "Asia/Beirut", "2026-03-29", true)
    ])
    func daylightSavingChangesDoNotShiftTheDay(
        moment: String, timeZone: String, day: String, isToday: Bool
    ) async throws {
        let day = try #require(Day(day))
        #expect(try await groups(at: moment, in: timeZone, due: day, planned: day)
            == (isToday ? ["Due today: Due", "Planned for today: Planned"] : []))
    }

    @Test func theListMovesWithTheDay() async throws {
        let bed = ViewTestbed(now: day(0, hour: 23))
        try await bed.task("Due", deadline: .december(14))
        try await bed.task("Planned", planned: .december(15))
        #expect(try await bed.view(.today()).outline == ["Due today: Due"])

        bed.clock.advance(by: 3_600)

        #expect(try await bed.view(.today()).outline == ["Overdue: Due", "Planned for today: Planned"])
    }
}
