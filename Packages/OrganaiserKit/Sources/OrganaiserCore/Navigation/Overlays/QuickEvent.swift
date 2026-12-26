import Foundation

/// The Event that a line written in quick entry in the Calendar stands for, such as "call tomorrow 15:00".
struct QuickEvent: Sendable {
    /// Creates it in the default calendar.
    let command: CreateEvent
    /// When it is, shown while the user writes: "Sat, Dec 26, 15:00 – 16:00", or "Fri, Dec 25, all day".
    let summary: String

    init(_ text: String, now: Date, timeZone: TimeZone, locale: Locale) {
        let phrase = EventPhrase(text, now: now, timeZone: timeZone)
        let times = phrase.times(in: timeZone)
        command = CreateEvent(
            calendarID: nil, title: phrase.title.isEmpty ? Event.untitled : phrase.title, start: times.start,
            end: times.end, isAllDay: phrase.isAllDay)

        let today = Day(containing: now, in: timeZone)
        let day = phrase.day.name(today: today, in: locale)
        let last = Day(containing: times.end.addingTimeInterval(-1), in: timeZone)
        summary = if !phrase.isAllDay {
            "\(day), \(times.start.clockText(in: timeZone)) – \(times.end.clockText(in: timeZone))"
        } else if last == phrase.day {
            "\(day), all day"
        } else {
            "\(day) – \(last.name(today: today, in: locale))"
        }
    }
}
