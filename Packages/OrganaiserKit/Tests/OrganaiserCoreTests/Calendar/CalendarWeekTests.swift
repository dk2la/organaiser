import Foundation
import OrganaiserCore
import Testing

struct CalendarWeekTests {
    @Test func theWeekStartsOnTheFirstWeekdayAndHasSevenDays() {
        let week = CalendarWeek(containing: day(3, hour: 15), timeZone: testTimeZone, firstWeekday: 2)

        #expect(week.start == day(0))
        #expect(week.days.map(\.start) == (0..<7).map { day($0) })
        #expect(week.interval == DateInterval(start: day(0), end: day(7)))
    }

    @Test func aWeekCanStartOnSunday() {
        let week = CalendarWeek(containing: day(0, hour: 9), timeZone: testTimeZone, firstWeekday: 1)

        #expect(week.start == day(-1))
    }

    @Test func navigatesToTheNextAndPreviousWeek() {
        let week = CalendarWeek(containing: day(3), timeZone: testTimeZone, firstWeekday: 2)

        #expect(week.next.start == day(7))
        #expect(week.previous.start == day(-7))
        #expect(week.next.previous == week)
    }

    @Test func aDayHasItsAllDayEventsAndItsTimedEventsInStartOrder() {
        let week = CalendarWeek(containing: day(0), timeZone: testTimeZone, firstWeekday: 2)
        let events: [Event] = [
            .sample("Lunch", calendar: .home, start: day(1, hour: 13)),
            .sample("Trip", calendar: .home, start: day(0), hours: 48, isAllDay: true),
            .sample("Standup", calendar: .work, start: day(1, hour: 10)),
            .sample("Late call", calendar: .work, start: day(1, hour: 23), hours: 2)
        ]

        let tuesday = week.days[1].schedule(of: events)
        let wednesday = week.days[2].schedule(of: events)

        #expect(tuesday.allDay.map(\.title) == ["Trip"])
        #expect(tuesday.timed.map(\.event.title) == ["Standup", "Lunch", "Late call"])
        #expect(wednesday.allDay.isEmpty)
        #expect(wednesday.timed.map(\.event.title) == ["Late call"])
    }

    @Test func timedEventsArePlacedByMinuteWithinTheDay() throws {
        let week = CalendarWeek(containing: day(0), timeZone: testTimeZone, firstWeekday: 2)
        let events: [Event] = [.sample("Late call", calendar: .work, start: day(0, hour: 23), hours: 2)]

        let monday = try #require(week.days[0].schedule(of: events).timed.first)
        let tuesday = try #require(week.days[1].schedule(of: events).timed.first)

        #expect((monday.startMinute, monday.endMinute) == (23 * 60, 24 * 60))
        #expect((tuesday.startMinute, tuesday.endMinute) == (0, 60))
    }

    @Test func overlappingEventsGetSideBySideLanes() {
        let week = CalendarWeek(containing: day(0), timeZone: testTimeZone, firstWeekday: 2)
        let events: [Event] = [
            .sample("A", calendar: .home, start: day(0, hour: 9), hours: 2),
            .sample("B", calendar: .work, start: day(0, hour: 10), hours: 2),
            .sample("C", calendar: .work, start: day(0, hour: 11)),
            .sample("D", calendar: .work, start: day(0, hour: 14))
        ]

        let timed = week.days[0].schedule(of: events).timed

        #expect(timed.map(\.lane) == [0, 1, 0, 0])
        #expect(timed.map(\.laneCount) == [2, 2, 2, 1])
    }
}
