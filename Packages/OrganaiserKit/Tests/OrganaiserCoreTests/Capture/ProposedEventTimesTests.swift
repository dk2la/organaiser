import Foundation
import OrganaiserCore
import Testing

/// Changing when a proposed Event takes place, as the fields of its row do.
struct ProposedEventTimesTests {
    private let berlin = TimeZone(identifier: "Europe/Berlin") ?? .gmt

    private func moment(_ text: String) -> Date { (try? Date(text, strategy: .iso8601)) ?? .distantPast }

    private func event(_ start: String, _ end: String) -> CreateEvent {
        CreateEvent(calendarID: nil, title: "Call", start: moment(start), end: moment(end))
    }

    @Test func anotherStartKeepsTheLength() {
        var event = event("2026-12-18T15:00:00+01:00", "2026-12-18T16:30:00+01:00")
        event.move(to: moment("2026-12-18T09:00:00+01:00"))
        #expect(event.end == moment("2026-12-18T10:30:00+01:00"))
    }

    @Test func anotherDayKeepsTheTimeOfDayAlsoWhenTheClocksChange() {
        var event = event("2026-03-27T15:00:00+01:00", "2026-03-27T16:00:00+01:00")
        event.move(to: Day(year: 2026, month: 3, day: 30), in: berlin)
        #expect(event.start == moment("2026-03-30T15:00:00+02:00"))
        #expect(event.end == moment("2026-03-30T16:00:00+02:00"))
    }

    @Test func theEndIsTheNextSuchTimeAfterTheStart() {
        var event = event("2026-12-18T23:00:00+01:00", "2026-12-18T23:30:00+01:00")
        event.setTimeOfEnd(moment("2026-12-18T00:30:00+01:00"), in: berlin)
        #expect(event.end == moment("2026-12-19T00:30:00+01:00"))
        event.setTimeOfEnd(moment("2026-12-19T23:45:00+01:00"), in: berlin)
        #expect(event.end == moment("2026-12-18T23:45:00+01:00"))
    }

    @Test func anEventOfSeveralDaysStillEndsOnItsLastDay() {
        var event = event("2026-12-18T10:00:00+01:00", "2026-12-20T18:00:00+01:00")
        event.setTimeOfEnd(moment("2026-12-20T17:00:00+01:00"), in: berlin)
        #expect(event.end == moment("2026-12-20T17:00:00+01:00"))
    }

    @Test func allDayTakesTheWholeDaysAndBackAnHourInTheMorning() {
        var event = event("2026-12-18T23:00:00+01:00", "2026-12-19T00:00:00+01:00")
        event.setAllDay(true, in: berlin)
        #expect(event.start == moment("2026-12-18T00:00:00+01:00"))
        #expect(event.end == moment("2026-12-19T00:00:00+01:00"))
        event.setAllDay(false, in: berlin)
        #expect(event.start == moment("2026-12-18T09:00:00+01:00"))
        #expect(event.end == moment("2026-12-18T10:00:00+01:00"))
    }
}
