import Foundation

/// One week of the Calendar's week view: seven days starting on the user's first weekday,
/// in the user's time zone.
public struct CalendarWeek: Hashable, Sendable {
    public let start: Date
    public let timeZone: TimeZone
    /// 1 = Sunday, 2 = Monday, … (as `Calendar.firstWeekday`).
    public let firstWeekday: Int

    /// The week that contains `date`.
    public init(containing date: Date, timeZone: TimeZone, firstWeekday: Int) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.firstWeekday = firstWeekday
        let startOfDay = calendar.startOfDay(for: date)
        let daysIntoWeek = (calendar.component(.weekday, from: startOfDay) - firstWeekday + 7) % 7
        start = calendar.date(byAdding: .day, value: -daysIntoWeek, to: startOfDay) ?? startOfDay
        self.timeZone = timeZone
        self.firstWeekday = firstWeekday
    }

    /// The seven days, first weekday first.
    public var days: [CalendarDay] {
        (0..<7).map { offset in
            let dayStart = shifted(byDays: offset)
            return CalendarDay(interval: DateInterval(start: dayStart, end: shifted(byDays: offset + 1)))
        }
    }

    /// From the first day's midnight to the midnight after the last day.
    public var interval: DateInterval {
        DateInterval(start: start, end: shifted(byDays: 7))
    }

    public var next: CalendarWeek { week(at: shifted(byDays: 7)) }
    public var previous: CalendarWeek { week(at: shifted(byDays: -7)) }

    private func week(at date: Date) -> CalendarWeek {
        CalendarWeek(containing: date, timeZone: timeZone, firstWeekday: firstWeekday)
    }

    private func shifted(byDays days: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(byAdding: .day, value: days, to: start) ?? start
    }
}

/// One day of the week view, from midnight to midnight in the user's time zone.
public struct CalendarDay: Hashable, Sendable, Identifiable {
    public let interval: DateInterval

    public var start: Date { interval.start }
    public var id: Date { start }

    /// The Events of this day laid out for the week view.
    public func schedule(of events: [Event]) -> DaySchedule {
        let allDay = events
            .filter { $0.isAllDay && $0.start < interval.end && $0.end > interval.start }
            .sorted { ($0.start, $0.title) < ($1.start, $1.title) }
        let timed = events
            .filter { !$0.isAllDay && overlaps($0) }
            .sorted { ($0.start, $1.end, $0.title) < ($1.start, $0.end, $1.title) }
            .map { event in
                TimedEvent(
                    event: event,
                    startMinute: minute(of: max(event.start, interval.start)),
                    endMinute: minute(of: min(event.end, interval.end))
                )
            }
        return DaySchedule(allDay: allDay, timed: Self.assigningLanes(timed))
    }

    private func overlaps(_ event: Event) -> Bool {
        event.start < interval.end && (event.end > interval.start || event.start >= interval.start)
    }

    private func minute(of date: Date) -> Int {
        Int(date.timeIntervalSince(interval.start) / 60)
    }

    /// Puts overlapping Events side by side: each gets the first free lane, and every Event of a group
    /// of overlapping Events shares the group's lane count.
    private static func assigningLanes(_ events: [TimedEvent]) -> [TimedEvent] {
        var result: [TimedEvent] = []
        var group: [TimedEvent] = []
        var groupEnd = Int.min
        var laneEnds: [Int] = []

        func closeGroup() {
            result += group.map { event in
                var event = event
                event.laneCount = laneEnds.count
                return event
            }
            group = []
            laneEnds = []
        }

        for var event in events {
            if event.startMinute >= groupEnd { closeGroup() }
            let end = max(event.endMinute, event.startMinute + 1)
            if let free = laneEnds.firstIndex(where: { $0 <= event.startMinute }) {
                event.lane = free
                laneEnds[free] = end
            } else {
                event.lane = laneEnds.count
                laneEnds.append(end)
            }
            groupEnd = group.isEmpty ? end : max(groupEnd, end)
            group.append(event)
        }
        closeGroup()
        return result
    }
}

/// A day's Events as the week view draws them.
public struct DaySchedule: Hashable, Sendable {
    /// All-day Events that cover this day.
    public var allDay: [Event]
    /// Timed Events overlapping this day, earliest first.
    public var timed: [TimedEvent]
}

/// A timed Event placed on one day: its part of the day in minutes after midnight, and its lane
/// among overlapping Events.
public struct TimedEvent: Hashable, Sendable, Identifiable {
    public var event: Event
    /// Start within this day (0 if it began the day before).
    public var startMinute: Int
    /// End within this day (the day's length in minutes if it ends on a later day).
    public var endMinute: Int
    /// 0-based column among overlapping Events.
    public var lane = 0
    /// How many columns the overlapping Events need.
    public var laneCount = 1

    public var id: EventRef { event.ref }
}
