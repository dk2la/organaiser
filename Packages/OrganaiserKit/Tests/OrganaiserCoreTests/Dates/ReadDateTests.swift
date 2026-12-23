import Foundation
import OrganaiserCore
import Testing

/// `read_date`: the days a text in English or Russian can mean, best first.
/// Unless a test says otherwise, now is Thursday 17 December 2026, 14:30 in Moscow.
struct ReadDateTests {
    @Test(arguments: [
        ("today", ["2026-12-17"]),
        ("tomorrow", ["2026-12-18"]),
        ("the day after tomorrow", ["2026-12-19"]),
        ("сегодня", ["2026-12-17"]),
        ("завтра", ["2026-12-18"]),
        ("на завтра", ["2026-12-18"]),
        ("послезавтра", ["2026-12-19"])
    ])
    func nearDays(text: String, days: [String]) async throws {
        #expect(try await read(text) == days)
    }

    @Test(arguments: [
        ("tom", ["2026-12-18"]),
        ("to", ["2026-12-17", "2026-12-18"]),
        ("завт", ["2026-12-18"]),
        ("сег", ["2026-12-17"]),
        ("day after", ["2026-12-19"])
    ])
    func anUnfinishedWordAlreadyOffersItsDay(text: String, days: [String]) async throws {
        #expect(try await read(text) == days)
    }

    @Test(arguments: [
        "", "   ", "milk", "tomorrow milk", "call mom tomorrow", "молоко", "завтрак", "tomorow", "on", "the", ".", "-",
        "😀"
    ])
    func aTextThatIsNotADateGivesNothing(text: String) async throws {
        #expect(try await read(text).isEmpty)
    }

    @Test(arguments: ["TOMORROW", "  Tomorrow ", "ЗАВТРА", "\tзавтра\n"])
    func caseAndExtraSpacesDoNotMatter(text: String) async throws {
        #expect(try await read(text) == ["2026-12-18"])
    }

    @Test(arguments: [
        ("in 3 days", ["2026-12-20"]),
        ("in 1 day", ["2026-12-18"]),
        ("in three days", ["2026-12-20"]),
        ("3 days", ["2026-12-20"]),
        ("3d", ["2026-12-20", "2027-12-03"]),
        ("in a week", ["2026-12-24"]),
        ("in 2 weeks", ["2026-12-31"]),
        ("in a month", ["2027-01-17"]),
        ("in 2 years", ["2028-12-17"]),
        ("через 3 дня", ["2026-12-20"]),
        ("через три дня", ["2026-12-20"]),
        ("через 5 дней", ["2026-12-22"]),
        ("3 дня", ["2026-12-20"]),
        ("через день", ["2026-12-18"]),
        ("через неделю", ["2026-12-24"]),
        ("через одну неделю", ["2026-12-24"]),
        ("через две недели", ["2026-12-31"]),
        ("через месяц", ["2027-01-17"]),
        ("через 2 месяца", ["2027-02-17"]),
        ("через год", ["2027-12-17"])
    ])
    func anAmountOfTimeFromToday(text: String, days: [String]) async throws {
        #expect(try await read(text) == days)
    }

    @Test(arguments: [
        ("in 3", ["2026-12-20", "2027-01-07", "2027-03-17", "2029-12-17"]),
        ("in 3 w", ["2027-01-07"]),
        ("in a w", ["2026-12-24"]),
        ("через 3", ["2026-12-20", "2027-01-07", "2027-03-17", "2029-12-17"]),
        ("через нед", ["2026-12-24"]),
        ("через 3 м", ["2027-03-17"])
    ])
    func anUnfinishedAmountOffersEveryUnitItCanHave(text: String, days: [String]) async throws {
        #expect(try await read(text) == days)
    }

    @Test(arguments: ["in 99999999999999999999 days", "in 9999 years", "in -3 days", "in 3 cats", "in 0 3"])
    func anImpossibleAmountGivesNothing(text: String) async throws {
        #expect(try await read(text).isEmpty)
    }

    @Test(arguments: [
        ("end of month", ["2026-12-31"]),
        ("the end of the month", ["2026-12-31"]),
        ("by end of next month", ["2027-01-31"]),
        ("end of year", ["2026-12-31"]),
        ("end of next year", ["2027-12-31"]),
        ("конец месяца", ["2026-12-31"]),
        ("в конце месяца", ["2026-12-31"]),
        ("до конца следующего месяца", ["2027-01-31"]),
        ("к концу года", ["2026-12-31"]),
        ("next week", ["2026-12-21", "2026-12-26"]),
        ("на следующей неделе", ["2026-12-21"]),
        ("next month", ["2027-01-01"]),
        ("в следующем месяце", ["2027-01-01"]),
        ("next year", ["2027-01-01"]),
        ("в следующем году", ["2027-01-01"]),
        ("weekend", ["2026-12-19"]),
        ("this weekend", ["2026-12-19"]),
        ("next weekend", ["2026-12-26"]),
        ("на выходных", ["2026-12-19"]),
        ("в следующие выходные", ["2026-12-26"])
    ])
    func weeksMonthsAndYears(text: String, days: [String]) async throws {
        #expect(try await read(text) == days)
    }

    /// People mean the last working day or the last day; the menu offers both.
    @Test(arguments: ["end of week", "end of the week", "конец недели", "до конца недели"])
    func theEndOfTheWeekIsFridayOrSunday(text: String) async throws {
        #expect(try await read(text) == ["2026-12-18", "2026-12-20"])
        #expect(try await read(text, at: "2026-12-19T12:00:00+03:00") == ["2026-12-20"])
    }

    @Test(arguments: [
        ("end", ["2026-12-18", "2026-12-20", "2026-12-25", "2026-12-27", "2026-12-31", "2027-01-31", "2027-12-31"]),
        ("end of m", ["2026-12-31"]),
        ("в конце м", ["2026-12-31"]),
        ("next mon", ["2026-12-21", "2027-01-01"])
    ])
    func anUnfinishedPeriodOffersEveryDayItCanBecome(text: String, days: [String]) async throws {
        #expect(try await read(text) == days)
    }

    @Test func eachDayHasALabelForTheMenu() async throws {
        let matches = try await commandLayer(at: "2026-12-17T14:30:00+03:00").execute(ReadDate(text: "to"), as: .user)

        #expect(matches.map(\.label) == ["Today", "Tomorrow"])
    }

    @Test func aLaterDayIsLabeledWithItsWeekdayAndDate() async throws {
        let commands = try commandLayer(at: "2026-12-30T14:30:00+03:00")

        let nextYear = try await commands.execute(ReadDate(text: "послезавтра"), as: .user)
        let later = try await commandLayer(at: "2026-12-17T14:30:00+03:00").execute(ReadDate(text: "25.12"), as: .user)

        #expect(nextYear.map(\.label) == ["Fri, Jan 1, 2027"])
        #expect(later.map(\.label) == ["Fri, Dec 25"])
    }

    @Test(arguments: [
        ("friday", ["2026-12-18"]),
        ("fri", ["2026-12-18"]),
        ("on Monday", ["2026-12-21"]),
        ("tues", ["2026-12-22"]),
        ("wed", ["2026-12-23"]),
        ("sat", ["2026-12-19"]),
        ("this sunday", ["2026-12-20"]),
        ("пт", ["2026-12-18"]),
        ("пт.", ["2026-12-18"]),
        ("пятница", ["2026-12-18"]),
        ("в пятницу", ["2026-12-18"]),
        ("к пятнице", ["2026-12-18"]),
        ("до пятницы", ["2026-12-18"]),
        ("в пн", ["2026-12-21"]),
        ("во вторник", ["2026-12-22"]),
        ("в среду", ["2026-12-23"]),
        ("сб", ["2026-12-19"]),
        ("вс", ["2026-12-20"]),
        ("в это воскресенье", ["2026-12-20"])
    ])
    func aWeekdayIsTheComingOne(text: String, days: [String]) async throws {
        #expect(try await read(text) == days)
    }

    @Test(arguments: ["thursday", "thu", "четверг", "чт", "ЧЕТВЁРГ"])
    func todaysWeekdayIsTodayAndThenAWeekLater(text: String) async throws {
        #expect(try await read(text) == ["2026-12-17", "2026-12-24"])
    }

    /// "Next" means the week after this one, and weeks start on Monday.
    @Test(arguments: [
        ("next monday", ["2026-12-21"]),
        ("next fri", ["2026-12-25"]),
        ("next sunday", ["2026-12-27"]),
        ("в следующий понедельник", ["2026-12-21"]),
        ("в следующую пятницу", ["2026-12-25"]),
        ("следующее воскресенье", ["2026-12-27"]),
        ("в след. пт", ["2026-12-25"])
    ])
    func nextWeekdayIsInTheFollowingWeek(text: String, days: [String]) async throws {
        #expect(try await read(text) == days)
    }

    @Test(arguments: [
        ("t", ["2026-12-17", "2026-12-18", "2026-12-22", "2026-12-24"]),
        ("s", ["2026-12-19", "2026-12-20"]),
        ("в", ["2026-12-19", "2026-12-20", "2026-12-22"]),
        ("в п", ["2026-12-18", "2026-12-19", "2026-12-21"]),
        ("next t", ["2026-12-22", "2026-12-24"]),
        ("в следующий по", ["2026-12-21"]),
        ("в следующую с", ["2026-12-23", "2026-12-26"])
    ])
    func anUnfinishedWeekdayOffersEveryDayItCanBecome(text: String, days: [String]) async throws {
        #expect(try await read(text) == days)
    }
}

/// The days `text` means, as `YYYY-MM-DD`, best first.
func read(
    _ text: String, at now: String = "2026-12-17T14:30:00+03:00", in timeZone: String = "Europe/Moscow"
) async throws -> [String] {
    try await commandLayer(at: now, in: timeZone).execute(ReadDate(text: text), as: .user).map(\.day.description)
}

func commandLayer(at now: String, in timeZone: String = "Europe/Moscow") throws -> CommandLayer {
    let clock = FixedWallClock(
        now: try Date(now, strategy: .iso8601), timeZone: try #require(TimeZone(identifier: timeZone)))
    return CommandLayer(store: InMemoryTrackerStore(), clock: clock)
}
