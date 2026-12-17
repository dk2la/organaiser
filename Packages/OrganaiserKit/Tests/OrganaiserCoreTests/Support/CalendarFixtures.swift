import Foundation
import OrganaiserCore

/// The time zone of every calendar test (also `FixedWallClock`'s default).
let testTimeZone = TimeZone(identifier: "Europe/Moscow") ?? .gmt

/// Midnight (or `hour`:00) in Moscow, `offset` days after Monday 14 December 2026.
func day(_ offset: Int, hour: Int = 0) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = testTimeZone
    let components = DateComponents(year: 2026, month: 12, day: 14 + offset, hour: hour)
    // The components are always valid.
    // swiftlint:disable:next force_unwrapping
    return calendar.date(from: components)!
}

extension CalendarInfo {
    static let home = CalendarInfo(
        id: "home", title: "Home", color: CalendarColor(red: 0.2, green: 0.6, blue: 1), isWritable: true
    )
    static let work = CalendarInfo(
        id: "work", title: "Work", color: CalendarColor(red: 1, green: 0.4, blue: 0.2), isWritable: true
    )
}

extension Event {
    /// A one-hour, non-recurring Event.
    static func sample(
        _ title: String, calendar: CalendarInfo, start: Date, hours: Double = 1, isAllDay: Bool = false
    ) -> Event {
        Event(
            ref: EventRef(eventID: "\(calendar.id)-\(title)", occurrenceDate: nil),
            calendarID: calendar.id,
            title: title,
            start: start,
            end: start.addingTimeInterval(hours * 3600),
            isAllDay: isAllDay
        )
    }
}
