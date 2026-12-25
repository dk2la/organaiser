import Foundation
@testable import OrganaiserCore
import Testing

/// Days are written in the order of the user's region.
struct DayNameTests {
    private let american = Locale(identifier: "en_US")
    private let british = Locale(identifier: "en_GB")
    private let christmas = Day(year: 2026, month: 12, day: 25)

    @Test func aDayHasItsYearOnlyWhenItIsAnotherOne() {
        #expect(christmas.name(today: christmas, in: american) == "Fri, Dec 25")
        #expect(christmas.name(today: Day(year: 2027, month: 1, day: 1), in: american) == "Fri, Dec 25, 2026")
        #expect(christmas.monthAndDay(in: british) == "25 Dec")
    }

    @Test(arguments: [
        ("en_US", "Dec 14 – 27", "Nov 30 – Dec 13", "Dec 28 – Jan 10"),
        ("en_GB", "14 – 27 Dec", "30 Nov – 13 Dec", "28 Dec – 10 Jan")
    ])
    func aStretchOfDaysHasNoYears(_ locale: String, _ inAMonth: String, _ overAMonth: String, _ overAYear: String) {
        let locale = Locale(identifier: locale)
        let monday = Day(year: 2026, month: 12, day: 14)
        #expect(monday.name(through: monday.adding(days: 13), in: locale) == inAMonth)
        #expect(monday.adding(days: -14).name(through: monday.adding(days: -1), in: locale) == overAMonth)
        #expect(monday.adding(days: 14).name(through: monday.adding(days: 27), in: locale) == overAYear)
    }

    @Test func datesInMenusFollowTheRegionOfTheClock() async throws {
        let clock = FixedWallClock(now: day(0, hour: 10), locale: british)
        let commands = CommandLayer(store: InMemoryTrackerStore(), clock: clock)
        let found = try await commands.execute(ReadDate(text: "25.12"), as: .user)
        #expect(found.map(\.label) == ["Fri 25 Dec"])
    }
}
