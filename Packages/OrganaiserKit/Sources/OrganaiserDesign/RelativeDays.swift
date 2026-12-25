import Foundation
import OrganaiserCore

/// Today, and how days are written relative to it: "Today", "Tomorrow", "Yesterday", otherwise a short
/// date such as "Fri, Dec 18". Today, the time zone and the locale are injected so the text is testable.
public struct RelativeDays: Hashable, Sendable {
    public var today: Day
    public var timeZone: TimeZone
    public var locale: Locale

    public init(today: Day, timeZone: TimeZone, locale: Locale) {
        self.today = today
        self.timeZone = timeZone
        self.locale = locale
    }

    /// Today is the day `now` falls on in `timeZone`.
    public init(now: Date, timeZone: TimeZone, locale: Locale) {
        self.init(today: Day(containing: now, in: timeZone), timeZone: timeZone, locale: locale)
    }

    /// Today on this device, in the user's time zone and locale.
    public static func current(now: Date = .now) -> RelativeDays {
        RelativeDays(now: now, timeZone: .current, locale: .current)
    }

    /// `day` as a short date, e.g. "Fri, Dec 18".
    public func date(_ day: Day) -> String {
        formatted(day) { $0.weekday(.abbreviated).month(.abbreviated).day() }
    }

    /// `day` relative to today: "Today", "Tomorrow", "Yesterday" or a short date.
    public func relative(_ day: Day) -> String {
        nearby(day) ?? date(day)
    }

    /// `day` in as few characters as possible, for rows and cards: "Today", "Tomorrow", "Yesterday", "Dec 18",
    /// or "Jan 5, 2027" in another year.
    public func short(_ day: Day) -> String {
        nearby(day) ?? formatted(day) { style in
            let style = style.month(.abbreviated).day()
            return day.year == today.year ? style : style.year()
        }
    }

    /// When something happened, as short as possible: the time today, e.g. "2:05 PM", otherwise the day (`short`).
    public func moment(_ time: Date) -> String {
        let day = Day(containing: time, in: timeZone)
        guard day == today else { return short(day) }
        return time.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: timeZone))
    }

    /// `day` for VoiceOver, in the middle of a sentence: "today", "yesterday", "Friday, December 18".
    public func spoken(_ day: Day) -> String {
        nearby(day)?.lowercased() ?? formatted(day) { style in
            let style = style.weekday(.wide).month(.wide).day()
            return day.year == today.year ? style : style.year()
        }
    }

    private func nearby(_ day: Day) -> String? {
        switch day {
        case today: "Today"
        case today.adding(days: 1): "Tomorrow"
        case today.adding(days: -1): "Yesterday"
        default: nil
        }
    }

    private func formatted(_ day: Day, _ fields: (Date.FormatStyle) -> Date.FormatStyle) -> String {
        let style = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, timeZone: timeZone)
        return day.start(in: timeZone).formatted(fields(style))
    }
}
