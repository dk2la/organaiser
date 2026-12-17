import Foundation
import OrganaiserCore
import Testing

struct CalendarMonthTests {
    // December 2026 begins on a Tuesday (day(-13)) and ends on a Thursday (day(17)).

    @Test func theMonthGridIsWholeWeeksFromTheFirstWeekday() {
        let month = CalendarMonth(containing: day(3, hour: 15), timeZone: testTimeZone, firstWeekday: 2)

        #expect(month.start == day(-13))
        #expect(month.weeks.count == 5)
        #expect(month.weeks.allSatisfy { $0.count == 7 })
        #expect(month.weeks.first?.first?.start == day(-14))
        #expect(month.weeks.last?.last?.start == day(20))
        #expect(month.interval == DateInterval(start: day(-14), end: day(21)))
    }

    @Test func aMonthCanNeedSixWeekRows() {
        // August 2026 starts on a Saturday and has 31 days.
        let month = CalendarMonth(containing: day(-130), timeZone: testTimeZone, firstWeekday: 2)

        #expect(month.weeks.count == 6)
    }

    @Test func navigatesToTheNextAndPreviousMonthAcrossTheYear() {
        let month = CalendarMonth(containing: day(3), timeZone: testTimeZone, firstWeekday: 2)

        #expect(month.next.start == day(18))
        #expect(month.previous.start == day(-43))
        #expect(month.next.previous == month)
    }

    @Test func knowsWhichGridDaysBelongToTheMonth() throws {
        let month = CalendarMonth(containing: day(3), timeZone: testTimeZone, firstWeekday: 2)
        let firstRow = try #require(month.weeks.first)

        #expect(firstRow.map { month.contains($0) } == [false, true, true, true, true, true, true])
    }

    @Test func aDayListsItsEventsAllDayFirstThenByStart() {
        let month = CalendarMonth(containing: day(0), timeZone: testTimeZone, firstWeekday: 2)
        let events: [Event] = [
            .sample("Lunch", calendar: .home, start: day(1, hour: 13)),
            .sample("Trip", calendar: .home, start: day(0), hours: 48, isAllDay: true),
            .sample("Standup", calendar: .work, start: day(1, hour: 10)),
            .sample("Late call", calendar: .work, start: day(1, hour: 23), hours: 2),
            .sample("Next week", calendar: .work, start: day(8, hour: 10))
        ]
        let tuesday = month.weeks[2][1]
        let wednesday = month.weeks[2][2]

        #expect(tuesday.events(of: events).map(\.title) == ["Trip", "Standup", "Lunch", "Late call"])
        #expect(wednesday.events(of: events).map(\.title) == ["Late call"])
    }
}
