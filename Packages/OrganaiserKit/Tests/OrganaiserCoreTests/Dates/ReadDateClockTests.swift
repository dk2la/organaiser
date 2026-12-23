import Foundation
import OrganaiserCore
import Testing

/// `read_date` around midnight, the ends of months and years, leap days and daylight saving changes.
struct ReadDateClockTests {
    @Test func theDayChangesAtMidnightInTheUsersTimeZone() async throws {
        #expect(try await read("tomorrow", at: "2026-12-17T23:59:59+03:00") == ["2026-12-18"])
        #expect(try await read("tomorrow", at: "2026-12-18T00:00:00+03:00") == ["2026-12-19"])
        // The same moment is still the 17th in New York.
        #expect(try await read("tomorrow", at: "2026-12-18T00:00:00+03:00", in: "America/New_York") == ["2026-12-18"])
    }

    @Test func theWeekEndsOnSunday() async throws {
        let sunday = "2026-12-20T23:30:00+03:00"
        #expect(try await read("monday", at: sunday) == ["2026-12-21"])
        #expect(try await read("next monday", at: sunday) == ["2026-12-21"])
        #expect(try await read("next sunday", at: sunday) == ["2026-12-27"])
        #expect(try await read("end of week", at: sunday) == ["2026-12-20"])
        #expect(try await read("weekend", at: sunday) == ["2026-12-20"])
        #expect(try await read("next monday", at: "2026-12-21T00:30:00+03:00") == ["2026-12-28"])
    }

    @Test func theEndOfAMonth() async throws {
        let lastDay = "2027-01-31T23:30:00+03:00"
        #expect(try await read("tomorrow", at: lastDay) == ["2027-02-01"])
        #expect(try await read("end of month", at: lastDay) == ["2027-01-31"])
        #expect(try await read("end of next month", at: lastDay) == ["2027-02-28"])
        #expect(try await read("in a month", at: lastDay) == ["2027-02-28"])
        #expect(try await read("next month", at: lastDay) == ["2027-02-01"])
        #expect(try await read("30", at: lastDay) == ["2027-03-30"])
    }

    @Test func theEndOfAYear() async throws {
        let lastDay = "2026-12-31T23:30:00+03:00"
        #expect(try await read("завтра", at: lastDay) == ["2027-01-01"])
        #expect(try await read("в пятницу", at: lastDay) == ["2027-01-01"])
        #expect(try await read("конец года", at: lastDay) == ["2026-12-31"])
        #expect(try await read("31.12", at: lastDay) == ["2026-12-31"])
        #expect(try await read("1.1", at: lastDay) == ["2027-01-01"])
        #expect(try await read("in 2 months", at: lastDay) == ["2027-02-28"])
        #expect(try await read("31.12", at: "2027-01-01T00:30:00+03:00") == ["2027-12-31"])
    }

    @Test func aLeapDay() async throws {
        #expect(try await read("tomorrow", at: "2028-02-28T12:00:00+03:00") == ["2028-02-29"])
        #expect(try await read("tomorrow", at: "2027-02-28T12:00:00+03:00") == ["2027-03-01"])
        #expect(try await read("end of month", at: "2028-02-10T12:00:00+03:00") == ["2028-02-29"])
        #expect(try await read("29.02", at: "2028-02-29T12:00:00+03:00") == ["2028-02-29"])
        #expect(try await read("in a year", at: "2028-02-29T12:00:00+03:00") == ["2029-02-28"])
    }

    /// New York: 8 March 2026 has 23 hours, 1 November 2026 has 25.
    @Test func daylightSavingChangesDoNotShiftDays() async throws {
        let newYork = "America/New_York"
        #expect(try await read("tomorrow", at: "2026-03-07T23:30:00-05:00", in: newYork) == ["2026-03-08"])
        #expect(try await read("tomorrow", at: "2026-03-08T00:30:00-05:00", in: newYork) == ["2026-03-09"])
        #expect(try await read("in 2 days", at: "2026-03-07T23:30:00-05:00", in: newYork) == ["2026-03-09"])
        #expect(try await read("tomorrow", at: "2026-10-31T23:30:00-04:00", in: newYork) == ["2026-11-01"])
        #expect(try await read("tomorrow", at: "2026-11-01T00:30:00-04:00", in: newYork) == ["2026-11-02"])
        #expect(try await read("tomorrow", at: "2026-11-01T23:30:00-05:00", in: newYork) == ["2026-11-02"])
        #expect(try await read("in a week", at: "2026-11-01T00:30:00-04:00", in: newYork) == ["2026-11-08"])
    }

    /// Beirut changes its clocks at midnight: 29 March 2026 begins at 01:00.
    @Test func aDayThatDoesNotBeginAtMidnight() async throws {
        #expect(try await read("tomorrow", at: "2026-03-28T23:30:00+02:00", in: "Asia/Beirut") == ["2026-03-29"])
        #expect(try await read("29.03", at: "2026-03-28T23:30:00+02:00", in: "Asia/Beirut") == ["2026-03-29"])
        #expect(try await read("today", at: "2026-03-29T01:00:00+03:00", in: "Asia/Beirut") == ["2026-03-29"])
    }
}
