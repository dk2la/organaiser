import Foundation
import OrganaiserDesign
import Testing

struct RelativeMomentTests {
    @Test func todayShowsTheTimeAndOtherDaysTheDay() throws {
        let zone = try #require(TimeZone(identifier: "Europe/Berlin"))
        let now = try Date("2026-12-23T12:00:00Z", strategy: .iso8601)
        let days = RelativeDays(now: now, timeZone: zone, locale: Locale(identifier: "de_DE"))
        #expect(days.moment(now) == "13:00")
        #expect(days.moment(now.addingTimeInterval(-86_400)) == "Yesterday")
        #expect(days.moment(now.addingTimeInterval(-5 * 86_400)).contains("18"))
    }
}
