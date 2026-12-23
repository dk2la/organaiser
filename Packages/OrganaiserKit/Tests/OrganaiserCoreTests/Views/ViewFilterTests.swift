import Foundation
import OrganaiserCore
import Testing

/// Which Tasks a view shows: its conditions on properties, matching all or any, and nested in groups.
struct ViewFilterTests {
    private func tracker() async throws -> ViewTestbed {
        let bed = ViewTestbed()
        _ = try await bed.project("Organaiser", "ORG")
        _ = try await bed.project("Work", "WORK")
        try await bed.task("Sketch", in: "ORG", priority: .urgent, category: .started)
        try await bed.task("Report", in: "WORK", priority: .low, description: "For Anna, quarterly")
        try await bed.task("Buy milk")
        try await bed.task("Old plan", in: "WORK", category: .canceled)
        return bed
    }

    @Test func withoutAFilterEveryTaskIsShown() async throws {
        #expect(try await tracker().titles(TaskFilter()) == ["Sketch", "Report", "Buy milk", "Old plan"])
    }

    @Test func aProjectIsGivenByItsKeyInAnyCaseOrItsID() async throws {
        let bed = try await tracker()
        let work = try #require(try await bed.commands.execute(ListProjects(), as: .user).first { $0.key == "WORK" })

        #expect(try await bed.titles(where: TaskCondition(.project, .isOneOf, ["org"])) == ["Sketch"])
        #expect(try await bed.titles(where: TaskCondition(.project, .isOneOf, [work.id.uuidString]))
            == ["Report", "Old plan"])
        #expect(try await bed.titles(where: TaskCondition(.project, .isOneOf, ["ORG", "WORK"]))
            == ["Sketch", "Report", "Old plan"])
        #expect(try await bed.titles(where: TaskCondition(.project, .isNot, ["WORK"])) == ["Sketch", "Buy milk"])
        #expect(try await bed.titles(where: TaskCondition(.project, .hasNone)) == ["Buy milk"])
    }

    @Test func aStatusIsGivenByItsNameInEverySetOrItsID() async throws {
        let bed = try await tracker()
        let backlog = try await bed.commands.status("Backlog", in: "WORK")

        #expect(try await bed.titles(where: TaskCondition(.status, .isOneOf, ["backlog"])) == ["Report", "Buy milk"])
        #expect(try await bed.titles(where: TaskCondition(.status, .isOneOf, [backlog.id.uuidString])) == ["Report"])
        #expect(try await bed.titles(where: TaskCondition(.status, .isNot, ["Backlog", "Canceled"])) == ["Sketch"])
    }

    @Test func aStatusCategoryCoversEverySet() async throws {
        let bed = try await tracker()

        #expect(try await bed.titles(where: TaskCondition(.statusCategory, .isOneOf, ["started", "canceled"]))
            == ["Sketch", "Old plan"])
        #expect(try await bed.titles(where: TaskCondition(.statusCategory, .isNot, ["backlog"]))
            == ["Sketch", "Old plan"])
    }

    @Test func aTaskWithoutAPriorityIsNotLowButHasNone() async throws {
        let bed = try await tracker()

        #expect(try await bed.titles(where: TaskCondition(.priority, .isOneOf, ["urgent", "low"]))
            == ["Sketch", "Report"])
        #expect(try await bed.titles(where: TaskCondition(.priority, .isNot, ["low"]))
            == ["Sketch", "Buy milk", "Old plan"])
        #expect(try await bed.titles(where: TaskCondition(.priority, .hasNone)) == ["Buy milk", "Old plan"])
        #expect(try await bed.titles(where: TaskCondition(.priority, .hasAny)) == ["Sketch", "Report"])
        #expect(try await bed.titles(where: TaskCondition(.project, .hasAny)) == ["Sketch", "Report", "Old plan"])
    }

    @Test func textIsFoundInTheTitleAndDescriptionAndAsATaskKey() async throws {
        let bed = try await tracker()

        #expect(try await bed.titles(where: TaskCondition(.text, .includesAny, ["ANNA", "milk"]))
            == ["Report", "Buy milk"])
        #expect(try await bed.titles(where: TaskCondition(.text, .includesAll, ["report", "anna"])) == ["Report"])
        #expect(try await bed.titles(where: TaskCondition(.text, .includesNone, ["report", "milk"]))
            == ["Sketch", "Old plan"])
        #expect(try await bed.titles(where: TaskCondition(.text, .includesAny, ["org-1"])) == ["Sketch"])
    }

    @Test func conditionsMatchAllUnlessTheFilterSaysAny() async throws {
        let bed = try await tracker()
        let conditions = [
            TaskCondition(.project, .isOneOf, ["WORK"]), TaskCondition(.priority, .isOneOf, ["low", "urgent"])
        ]

        #expect(try await bed.titles(TaskFilter(conditions: conditions)) == ["Report"])
        #expect(try await bed.titles(TaskFilter(match: .any, conditions: conditions))
            == ["Sketch", "Report", "Old plan"])
    }

    @Test func groupsOfConditionsCanBeNested() async throws {
        let bed = try await tracker()
        // Open, and either without a Project or (in Work and with a priority).
        let filter = TaskFilter(
            conditions: [TaskCondition(.statusCategory, .isNot, ["completed", "canceled"])],
            groups: [TaskFilter(
                match: .any,
                conditions: [TaskCondition(.project, .hasNone)],
                groups: [TaskFilter(conditions: [
                    TaskCondition(.project, .isOneOf, ["WORK"]), TaskCondition(.priority, .isOneOf, ["low"])
                ])])])

        #expect(try await bed.titles(filter) == ["Report", "Buy milk"])
    }

    @Test func anEmptyGroupChangesNothing() async throws {
        let bed = try await tracker()
        let filter = TaskFilter(
            match: .any, conditions: [TaskCondition(.project, .isOneOf, ["ORG"])], groups: [TaskFilter()])

        #expect(try await bed.titles(filter) == ["Sketch"])
    }

    @Test func aRecordThatIsGoneMatchesNothing() async throws {
        let bed = try await tracker()

        #expect(try await bed.titles(where: TaskCondition(.project, .isOneOf, [UUID().uuidString])).isEmpty)
    }

    @Test(arguments: [
        (TaskCondition(.project, .isOneOf, ["XYZ"]), "There is no Project “XYZ”. Use one of: ORG, WORK."),
        (TaskCondition(.priority, .isOneOf, ["huge"]),
         "There is no Priority “huge”. Use one of: urgent, high, medium, low."),
        (TaskCondition(.priority, .before, ["high"]),
         "Priority cannot be compared with “before”. Use one of: is, isNot, hasNone, hasAny."),
        (TaskCondition(.status, .hasNone), "Status cannot be compared with “hasNone”. Use one of: is, isNot."),
        (TaskCondition(.priority, .isOneOf, []), "The condition on Priority needs a value."),
        (TaskCondition(.deadline, .isOneOf, ["someday"]), """
            “someday” is not a day. Write it as YYYY-MM-DD or use one of: today, yesterday, tomorrow, thisWeek, \
            lastWeek, nextWeek, thisMonth, lastMonth, nextMonth.
            """),
        (TaskCondition(.deadline, .before, ["today", "tomorrow"]),
         "The condition on Deadline with “before” needs exactly one value.")
    ])
    func aConditionThatMakesNoSenseIsRefused(condition: TaskCondition, message: String) async throws {
        let bed = try await tracker()

        await #expect(throws: CommandError.validation(field: "filter", message: message)) {
            try await bed.titles(where: condition)
        }
    }

    @Test func searchAndPlannedTasksIgnoreAView() async throws {
        let bed = ViewTestbed()
        try await bed.task("Buy milk", planned: .december(15))
        let view = ViewQuery(filter: TaskFilter(conditions: [TaskCondition(.priority, .isOneOf, ["urgent"])]))

        #expect(try await bed.view(view).groups.allSatisfy { $0.tasks.isEmpty })
        #expect(try await bed.commands.execute(SearchTasks(text: "milk"), as: .user).map(\.task.title) == ["Buy milk"])
        #expect(try await bed.commands.execute(ListPlannedTasks(), as: .user).flatMap(\.tasks).map(\.title)
            == ["Buy milk"])
    }
}

/// Conditions on days, with values that move with the day.
struct ViewDateFilterTests {
    @Test func aDayIsComparedWithADay() async throws {
        let bed = ViewTestbed()
        try await bed.task("Friday", deadline: .december(18))
        try await bed.task("Sunday", deadline: .december(20))
        try await bed.task("Someday")

        #expect(try await bed.titles(where: TaskCondition(.deadline, .isOneOf, ["2026-12-18", "2026-12-20"]))
            == ["Friday", "Sunday"])
        #expect(try await bed.titles(where: TaskCondition(.deadline, .isNot, ["2026-12-18"])) == ["Sunday", "Someday"])
        #expect(try await bed.titles(where: TaskCondition(.deadline, .before, ["2026-12-20"])) == ["Friday"])
        #expect(try await bed.titles(where: TaskCondition(.deadline, .after, ["2026-12-18"])) == ["Sunday"])
        #expect(try await bed.titles(where: TaskCondition(.deadline, .hasNone)) == ["Someday"])
        #expect(try await bed.titles(where: TaskCondition(.deadline, .hasAny)) == ["Friday", "Sunday"])
    }

    @Test(arguments: [
        ("today", ["14"]), ("yesterday", ["13"]), ("tomorrow", ["15"]),
        ("thisWeek", ["14", "15", "20"]), ("lastWeek", ["13"]), ("nextWeek", ["21"]),
        ("thisMonth", ["13", "14", "15", "20", "21"]), ("lastMonth", ["-1"]), ("nextMonth", ["32"])
    ])
    func aRelativeValueIsARangeOfDays(value: String, expected: [String]) async throws {
        let bed = ViewTestbed()
        for number in [-1, 13, 14, 15, 20, 21, 32] {
            try await bed.task("\(number)", planned: Day.december(1).adding(days: number - 1))
        }

        #expect(try await bed.titles(where: TaskCondition(.plannedDate, .isOneOf, [value])) == expected)
    }

    @Test func beforeAndAfterARangeLeaveTheWholeRangeOut() async throws {
        let bed = ViewTestbed()
        for number in [13, 14, 20, 21] { try await bed.task("\(number)", planned: .december(number)) }

        #expect(try await bed.titles(where: TaskCondition(.plannedDate, .before, ["thisWeek"])) == ["13"])
        #expect(try await bed.titles(where: TaskCondition(.plannedDate, .after, ["thisWeek"])) == ["21"])
    }

    @Test func todayMovesAtMidnightInTheUsersTimeZone() async throws {
        let bed = ViewTestbed(now: day(0, hour: 23))
        try await bed.task("Monday", deadline: .december(14))
        try await bed.task("Tuesday", deadline: .december(15))
        let today = TaskCondition(.deadline, .isOneOf, ["today"])
        let overdue = TaskCondition(.deadline, .before, ["today"])
        #expect(try await bed.titles(where: today) == ["Monday"])

        // 00:30 on Tuesday in Moscow, still Monday in UTC.
        bed.clock.advance(by: 1.5 * 3600)

        #expect(try await bed.titles(where: today) == ["Tuesday"])
        #expect(try await bed.titles(where: overdue) == ["Monday"])
    }

    @Test func theWeekMovesOverTheEndOfTheYear() async throws {
        let bed = ViewTestbed(now: day(13, hour: 12))  // Sunday 27 December
        try await bed.task("Sunday", planned: .december(27))
        try await bed.task("New Year", planned: Day(year: 2027, month: 1, day: 1))
        let thisWeek = TaskCondition(.plannedDate, .isOneOf, ["thisWeek"])
        #expect(try await bed.titles(where: thisWeek) == ["Sunday"])

        bed.clock.advance(by: 24 * 3600)

        #expect(try await bed.titles(where: thisWeek) == ["New Year"])
    }

    @Test func theWeekStartsOnTheUsersFirstWeekday() async throws {
        let bed = ViewTestbed(firstWeekday: 1)
        try await bed.task("Sunday 13", planned: .december(13))
        try await bed.task("Sunday 20", planned: .december(20))

        #expect(try await bed.titles(where: TaskCondition(.plannedDate, .isOneOf, ["thisWeek"])) == ["Sunday 13"])
    }

    @Test func aWeekWithADaylightSavingChangeHasSevenDays() async throws {
        let berlin = try #require(TimeZone(identifier: "Europe/Berlin"))
        // Saturday 27 March 2027; the clocks go forward in the night to Sunday.
        let saturday = Day(year: 2027, month: 3, day: 27)
        let clock = FixedWallClock(now: saturday.start(in: berlin), timeZone: berlin)
        let commands = CommandLayer(store: InMemoryTrackerStore(), clock: clock)
        for offset in 0...2 {
            _ = try await commands.execute(CreateTask(title: "\(27 + offset)"), as: .user)
            _ = try await commands.execute(
                SetTaskPlannedDate(task: "T-\(offset + 1)", plannedDate: saturday.adding(days: offset)), as: .user)
        }
        let query = ViewQuery(filter: TaskFilter(conditions: [TaskCondition(.plannedDate, .isOneOf, ["thisWeek"])]))

        let result = try await commands.execute(ListTasks(query), as: .user)

        #expect(result.groups.flatMap(\.tasks).map(\.title) == ["27", "28"])
    }

    @Test func createdAndCompletedAreDaysInTheUsersTimeZone() async throws {
        let bed = ViewTestbed(now: day(0, hour: 23))
        try await bed.task("Early")
        bed.clock.advance(by: 2 * 3600)
        try await bed.task("Late")
        _ = try await bed.commands.execute(MoveTask(task: "T-1", category: .completed), as: .user)

        #expect(try await bed.titles(where: TaskCondition(.created, .isOneOf, ["yesterday"])) == ["Early"])
        #expect(try await bed.titles(where: TaskCondition(.created, .isOneOf, ["2026-12-15"])) == ["Late"])
        #expect(try await bed.titles(where: TaskCondition(.completed, .isOneOf, ["today"])) == ["Early"])
        #expect(try await bed.titles(where: TaskCondition(.completed, .hasNone)) == ["Late"])
    }
}
