import Foundation
import OrganaiserCore
import Testing

/// `read_date` with a day of a month: "25.12", "25 dec", "25 декабря", "2026-12-25".
/// Unless a test says otherwise, now is Thursday 17 December 2026, 14:30 in Moscow.
struct ReadWrittenDateTests {
    @Test(arguments: [
        ("25.12", ["2026-12-25"]),
        ("25.12.", ["2026-12-25"]),
        ("5.1", ["2027-01-05"]),
        ("05.01", ["2027-01-05"]),
        ("25/12", ["2026-12-25"]),
        ("25-12", ["2026-12-25"]),
        ("25 dec", ["2026-12-25"]),
        ("25dec", ["2026-12-25"]),
        ("dec 25", ["2026-12-25"]),
        ("December 25th", ["2026-12-25"]),
        ("the 25th of December", ["2026-12-25"]),
        ("on 1 sept", ["2027-09-01"]),
        ("may 9", ["2027-05-09"]),
        ("25 декабря", ["2026-12-25"]),
        ("25 дек.", ["2026-12-25"]),
        ("25-го декабря", ["2026-12-25"]),
        ("до 9 мая", ["2027-05-09"]),
        ("25 января", ["2027-01-25"])
    ])
    func aDateWithoutAYearIsTheNextOne(text: String, days: [String]) async throws {
        #expect(try await read(text) == days)
    }

    @Test(arguments: ["17.12", "17 dec", "17 декабря", "17"])
    func aDateWithoutAYearCanBeToday(text: String) async throws {
        #expect(try await read(text) == ["2026-12-17"])
    }

    @Test(arguments: ["16.12", "16 dec", "16 декабря"])
    func aDateThatHasPassedIsNextYear(text: String) async throws {
        #expect(try await read(text) == ["2027-12-16"])
    }

    @Test(arguments: [
        ("25.12.2028", ["2028-12-25"]),
        ("25.12.28", ["2028-12-25"]),
        ("25/12/2028", ["2028-12-25"]),
        ("25 dec 2028", ["2028-12-25"]),
        ("December 25, 2028", ["2028-12-25"]),
        ("25 декабря 2028", ["2028-12-25"]),
        ("25 декабря 2028 г.", ["2028-12-25"]),
        ("25 декабря 2028 года", ["2028-12-25"]),
        ("2028-12-25", ["2028-12-25"]),
        ("2028-1-5", ["2028-01-05"]),
        ("1.12.2026", ["2026-12-01"]),
        ("2026-12-01", ["2026-12-01"])
    ])
    func aDateWithAYearIsThatDay(text: String, days: [String]) async throws {
        #expect(try await read(text) == days)
    }

    @Test(arguments: [
        ("25", ["2026-12-25"]),
        ("25th", ["2026-12-25"]),
        ("25-е", ["2026-12-25"]),
        ("25 числа", ["2026-12-25"]),
        ("5", ["2027-01-05"]),
        ("31", ["2026-12-31"])
    ])
    func aDayOfTheMonthAloneIsTheNextOne(text: String, days: [String]) async throws {
        #expect(try await read(text) == days)
    }

    @Test func aDayOfTheMonthSkipsMonthsWithoutIt() async throws {
        #expect(try await read("31", at: "2027-02-01T12:00:00+03:00") == ["2027-03-31"])
    }

    @Test(arguments: [
        ("25 d", ["2026-12-25", "2027-01-11"]),
        ("25 de", ["2026-12-25"]),
        ("25 ма", ["2027-03-25", "2027-05-25"]),
        ("25 дека", ["2026-12-25"]),
        ("dec 2", ["2027-12-02"]),
        ("25.", ["2026-12-25"]),
        ("25.12.2", ["2026-12-25"]),
        ("25.12.202", ["2026-12-25"]),
        ("25 dec 2", ["2026-12-25"]),
        ("25 декабря 202", ["2026-12-25"])
    ])
    func anUnfinishedDateAlreadyOffersItsDays(text: String, days: [String]) async throws {
        #expect(try await read(text) == days)
    }

    /// The day comes first, as in Russia and most of Europe; the American order is the second guess.
    @Test func aDateWithSlashesCanBeAmerican() async throws {
        #expect(try await read("12/25") == ["2026-12-25"])
        #expect(try await read("5/6") == ["2027-06-05", "2027-05-06"])
        #expect(try await read("5/6/2028") == ["2028-06-05", "2028-05-06"])
        #expect(try await read("6/5") == ["2027-05-06", "2027-06-05"])
    }

    @Test(arguments: [
        "31.02", "31 feb", "31 февраля", "30.02.2028", "2027-02-29", "29.02.2027", "31.04", "0.12", "12.13", "12.25",
        "32", "0", "25.0", "31/02", "1.2.3.4", "25..12", "25 dec milk", "2028-12", "100 dec", "99999999999999999999",
        "25.12.20288", "٢٥", "25 dec 2028 2029"
    ])
    func anImpossibleDayGivesNothing(text: String) async throws {
        #expect(try await read(text).isEmpty)
    }

    @Test func aLeapDayIsInTheNextLeapYear() async throws {
        #expect(try await read("29.02") == ["2028-02-29"])
        #expect(try await read("29 февраля") == ["2028-02-29"])
        #expect(try await read("29 feb", at: "2028-03-01T12:00:00+03:00") == ["2032-02-29"])
        #expect(try await read("29 feb", at: "2096-03-01T12:00:00+03:00") == ["2104-02-29"])
    }
}
