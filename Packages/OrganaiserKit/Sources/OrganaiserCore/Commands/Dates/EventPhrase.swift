import Foundation

/// An Event written in one line in English or Russian, such as "call tomorrow 15:00" or "созвон завтра в 15:00 на час".
/// Everything has a meaning: without a day it is today, without a time it takes the whole day.
public struct EventPhrase: Hashable, Sendable {
    /// What is left without the day, the time and the length, with a capital letter; empty when nothing is.
    public let title: String
    public let day: Day
    /// When it starts, in minutes after midnight; nil for an all-day Event.
    public let startMinute: Int?
    /// How long it takes, in minutes. An all-day Event takes whole days.
    public let length: Int

    public var isAllDay: Bool { startMinute == nil }

    init(title: String, day: Day, startMinute: Int?, length: Int) {
        self.title = title
        self.day = day
        self.startMinute = startMinute
        self.length = length
    }

    /// Reads the text as written at `now`. It needs no network.
    public init(_ text: String, now: Date, timeZone: TimeZone) {
        self = EventPhraseReader.phrase(in: text, now: now, timeZone: timeZone)
    }

    /// Start and end as the calendar stores them: an all-day Event ends at midnight after its last day.
    public func times(in timeZone: TimeZone) -> (start: Date, end: Date) {
        guard let startMinute else {
            let days = max(length / EventPhraseReader.minutesPerDay, 1)
            return (day.start(in: timeZone), day.adding(days: days).start(in: timeZone))
        }
        let start = day.date(atMinute: startMinute, in: timeZone)
        return (start, start.addingTimeInterval(Double(length) * 60))
    }
}

extension Day {
    /// The moment the clock shows `minute` minutes after midnight on this day.
    func date(atMinute minute: Int, in timeZone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = DateComponents(year: year, month: month, day: day, hour: minute / 60, minute: minute % 60)
        return calendar.date(from: components) ?? start(in: timeZone)
    }
}
