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

    /// Today on this device, in the user's time zone and locale.
    public static func current(now: Date = .now) -> RelativeDays {
        RelativeDays(today: Day(containing: now, in: .current), timeZone: .current, locale: .current)
    }

    /// `day` as a short date, e.g. "Fri, Dec 18".
    public func date(_ day: Day) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, timeZone: timeZone)
        style = style.weekday(.abbreviated).month(.abbreviated).day()
        return day.start(in: timeZone).formatted(style)
    }

    /// `day` relative to today: "Today", "Tomorrow", "Yesterday" or a short date.
    public func relative(_ day: Day) -> String {
        switch day {
        case today: "Today"
        case today.adding(days: 1): "Tomorrow"
        case today.adding(days: -1): "Yesterday"
        default: date(day)
        }
    }
}
