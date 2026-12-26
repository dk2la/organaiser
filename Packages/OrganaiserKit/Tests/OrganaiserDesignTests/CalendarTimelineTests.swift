import Foundation
import OrganaiserDesign
import Testing

/// Where a time sits in a day column of the week view and the iPhone day view, and where the now line goes.
struct CalendarTimelineTests {
    private static func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)! // swiftlint:disable:this force_unwrapping
        return calendar
    }

    private static func date(
        _ calendar: Calendar, _ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0
    ) -> Date {
        let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        return calendar.date(from: components)! // swiftlint:disable:this force_unwrapping
    }

    private let moscow = calendar("Europe/Moscow")

    @Test func aTimeSitsAtItsHourTimesTheHourHeight() {
        let timeline = CalendarTimeline(hourHeight: 36, calendar: moscow)
        let day = Self.date(moscow, 2026, 12, 17, 0)
        #expect(timeline.offset(of: day, onDayStarting: day) == 0)
        #expect(timeline.offset(of: Self.date(moscow, 2026, 12, 17, 9, 30), onDayStarting: day) == 342)
        #expect(timeline.offset(of: Self.date(moscow, 2026, 12, 17, 23, 45), onDayStarting: day) == 855)
    }

    @Test func theIPhoneDayViewUsesItsOwnHourHeight() {
        let timeline = CalendarTimeline(hourHeight: CalendarTimeline.iPhoneHourHeight, calendar: moscow)
        let day = Self.date(moscow, 2026, 12, 17, 0)
        #expect(timeline.offset(of: Self.date(moscow, 2026, 12, 17, 11, 20), onDayStarting: day) == 544)
        #expect(CalendarTimeline.macHourHeight == 48)
    }

    @Test func timesOutsideTheDayAreClampedToItsEdges() {
        let timeline = CalendarTimeline(hourHeight: 36, calendar: moscow)
        let day = Self.date(moscow, 2026, 12, 17, 0)
        #expect(timeline.offset(of: Self.date(moscow, 2026, 12, 16, 22), onDayStarting: day) == 0)
        #expect(timeline.offset(of: Self.date(moscow, 2026, 12, 18, 2), onDayStarting: day) == 864)
    }

    @Test func theNowLineIsOnlyOnToday() {
        let timeline = CalendarTimeline(hourHeight: 36, calendar: moscow)
        let now = Self.date(moscow, 2026, 12, 17, 11, 20)
        #expect(timeline.nowLineOffset(now: now, onDayStarting: Self.date(moscow, 2026, 12, 17, 0)) == 408)
        #expect(timeline.nowLineOffset(now: now, onDayStarting: Self.date(moscow, 2026, 12, 16, 0)) == nil)
        #expect(timeline.nowLineOffset(now: now, onDayStarting: Self.date(moscow, 2026, 12, 18, 0)) == nil)
    }

    @Test func onADaylightSavingDayTimesSitAtTheirClockTime() {
        // Berlin skips 2:00-3:00 on 29 March 2026: 10:00 is still drawn at the 10:00 hour line.
        let berlin = Self.calendar("Europe/Berlin")
        let timeline = CalendarTimeline(hourHeight: 36, calendar: berlin)
        let day = Self.date(berlin, 2026, 3, 29, 0)
        #expect(timeline.offset(of: Self.date(berlin, 2026, 3, 29, 10), onDayStarting: day) == 360)
    }
}
