import Foundation

/// One month of the Calendar's month view, in the user's time zone. The view shows it as a grid of
/// whole weeks starting on the user's first weekday, so the first and last rows may hold days of the
/// neighbouring months.
public struct CalendarMonth: Hashable, Sendable {
    /// Midnight on the first day of the month.
    public let start: Date
    public let timeZone: TimeZone
    /// 1 = Sunday, 2 = Monday, … (as `Calendar.firstWeekday`).
    public let firstWeekday: Int

    /// The month that contains `date`.
    public init(containing date: Date, timeZone: TimeZone, firstWeekday: Int) {
        let calendar = Self.gregorian(in: timeZone)
        start = calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
        self.timeZone = timeZone
        self.firstWeekday = firstWeekday
    }

    /// Midnight after the last day of the month.
    public var end: Date {
        Self.gregorian(in: timeZone).date(byAdding: .month, value: 1, to: start) ?? start
    }

    /// The rows of the month grid: whole weeks from the week of the first day to the week of the last.
    public var weeks: [[CalendarDay]] {
        var weeks: [[CalendarDay]] = []
        var week = CalendarWeek(containing: start, timeZone: timeZone, firstWeekday: firstWeekday)
        while week.start < end {
            weeks.append(week.days)
            week = week.next
        }
        return weeks
    }

    /// From the first grid day's midnight to the midnight after the last grid day.
    public var interval: DateInterval {
        let rows = weeks
        let first = rows.first?.first?.start ?? start
        let last = rows.last?.last?.interval.end ?? end
        return DateInterval(start: first, end: last)
    }

    public var next: CalendarMonth { month(at: end) }
    public var previous: CalendarMonth {
        month(at: Self.gregorian(in: timeZone).date(byAdding: .month, value: -1, to: start) ?? start)
    }

    /// True when `day` belongs to this month rather than to a neighbouring month shown in the grid.
    public func contains(_ day: CalendarDay) -> Bool {
        day.start >= start && day.start < end
    }

    private func month(at date: Date) -> CalendarMonth {
        CalendarMonth(containing: date, timeZone: timeZone, firstWeekday: firstWeekday)
    }

    private static func gregorian(in timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}

extension CalendarDay {
    /// The Events of this day as one list for a month view cell: all-day Events first, then timed
    /// Events by start (including those that began the day before).
    public func events(of events: [Event]) -> [Event] {
        let daySchedule = schedule(of: events)
        return daySchedule.allDay + daySchedule.timed.map(\.event)
    }
}
