import Foundation
import OrganaiserCore
import OrganaiserDesign
import Testing

/// The dates of a Task as small values, against an injected "today" (Mon 14 Dec 2026): a Deadline is red
/// when overdue or due today, orange within a week, gray otherwise.
struct TaskValueTests {
    @Test(arguments: [
        (-40, DeadlineUrgency.overdue, "Nov 4"),
        (-1, .overdue, "Yesterday"),
        (0, .today, "Today"),
        (1, .withinWeek, "Tomorrow"),
        (7, .withinWeek, "Dec 21"),
        (8, .later, "Dec 22"),
        (22, .later, "Jan 5, 2027")
    ])
    func aDeadlineAgainstToday(offset: Int, urgency: DeadlineUrgency, text: String) throws {
        let day = Fixtures.day(offset)

        let value = try #require(TaskValue.deadline(day, isClosed: false, on: Fixtures.calendarDay))

        #expect(DeadlineUrgency(deadline: day, today: Fixtures.today, isClosed: false) == urgency)
        #expect(value.text == text)
        #expect(value.color == urgency.color)
        #expect(value.systemImage == urgency.systemImage)
    }

    @Test(arguments: [
        (DeadlineUrgency.overdue, ColorRole.trackerDateDue, "calendar.badge.exclamationmark"),
        (.today, .trackerDateDue, "calendar.badge.clock"),
        (.withinWeek, .trackerDateSoon, "calendar.badge.clock"),
        (.later, .trackerTextSecondary, "calendar")
    ])
    func eachUrgencyHasAColorAndASymbol(urgency: DeadlineUrgency, color: ColorRole, symbol: String) {
        #expect(urgency.color == color)
        #expect(urgency.systemImage == symbol)
    }

    @Test(arguments: [-5, 0, 3])
    func aClosedTaskHasNoColoredMark(offset: Int) throws {
        let value = try #require(TaskValue.deadline(Fixtures.day(offset), isClosed: true, on: Fixtures.calendarDay))

        #expect(value.color == .trackerTextSecondary)
        #expect(value.systemImage == "calendar")
        #expect(!value.spoken.contains("overdue"))
    }

    /// 22:30 UTC on 14 December is already the 15th in Moscow and still the 14th in New York.
    @Test(arguments: [("Europe/Moscow", DeadlineUrgency.overdue), ("America/New_York", .today)])
    func todayIsTheDayInTheInjectedTimeZone(zone: String, urgency: DeadlineUrgency) throws {
        let now = try Date("2026-12-14T22:30:00Z", strategy: .iso8601)
        let timeZone = try #require(TimeZone(identifier: zone))
        let days = RelativeDays(now: now, timeZone: timeZone, locale: Fixtures.locale)

        let value = try #require(TaskValue.deadline(Fixtures.today, isClosed: false, on: days))

        #expect(value.systemImage == urgency.systemImage)
    }

    @Test(arguments: [(-1, "Yesterday"), (0, "Today"), (4, "Dec 18")])
    func aPlannedDateIsGrayWithItsOwnSymbol(offset: Int, text: String) throws {
        let value = try #require(TaskValue.planned(Fixtures.day(offset), isClosed: false, on: Fixtures.calendarDay))

        #expect(value.text == text)
        #expect(value.color == .trackerTextSecondary)
        #expect(value.systemImage == "sun.max")
    }

    @Test func aDateThatIsNotSetHasNoValue() {
        #expect(TaskValue.deadline(nil, isClosed: false, on: Fixtures.calendarDay) == nil)
        #expect(TaskValue.planned(nil, isClosed: false, on: Fixtures.calendarDay) == nil)
    }

    @Test func aClosedTaskDropsItsPlannedDate() {
        #expect(TaskValue.planned(Fixtures.today, isClosed: true, on: Fixtures.calendarDay) == nil)
    }

    @Test func voiceOverHearsWhatTheDateIs() throws {
        let days = Fixtures.calendarDay
        let overdue = TaskValue.deadline(Fixtures.day(-3), isClosed: false, on: days)
        let today = TaskValue.deadline(Fixtures.today, isClosed: false, on: days)
        let planned = TaskValue.planned(Fixtures.day(4), isClosed: false, on: days)

        #expect(overdue?.spoken == "overdue, deadline Friday, December 11")
        #expect(today?.spoken == "deadline today")
        #expect(planned?.spoken == "planned for Friday, December 18")
    }

    @Test func earlierTaskKeysAreShownAfterASearch() {
        #expect(TaskValue.earlierKeys([]) == nil)
        let keys = [TaskKey(prefix: "T", number: 3), TaskKey(prefix: "WORK", number: 7)]
        #expect(TaskValue.earlierKeys(keys)?.text == "was T-3, WORK-7")
    }
}
