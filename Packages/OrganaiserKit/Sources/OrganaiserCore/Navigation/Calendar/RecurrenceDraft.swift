import Foundation

/// How an Event repeats while the user sets it.
public struct RecurrenceDraft: Hashable, Sendable {
    public enum Choice: Hashable, Sendable {
        case never
        /// A rule set in another app that Organaiser cannot show; kept unless the user picks another one.
        case custom
        case every(Recurrence.Frequency)
    }

    public var choice: Choice
    /// Every `interval` days, weeks, months or years.
    public var interval: Int
    /// The days of a weekly Event; at least one.
    public var weekdays: Set<Weekday>
    public var hasEnd: Bool
    /// No occurrence starts after this moment.
    public var end: Date

    /// The rule the draft started from.
    private let saved: Recurrence?
    private let isRecurring: Bool
    private let start: Date
    private let calendar: Calendar

    init(of event: Event, in timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        self.calendar = calendar
        start = event.start
        isRecurring = event.isRecurring
        let rule = event.recurrence
        saved = rule
        choice = rule.map { .every($0.frequency) } ?? (event.isRecurring ? .custom : .never)
        interval = rule?.interval ?? 1
        weekdays = Set(rule?.weekdays ?? [Weekday(of: event.start, in: calendar)])
        hasEnd = rule?.end != nil
        let monthLater = calendar.date(byAdding: .month, value: 1, to: event.start) ?? event.start
        let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: monthLater)) ?? monthLater
        end = rule?.end ?? nextDay.addingTimeInterval(-1)
    }

    /// Whether "Custom" is one of the choices.
    public var canBeCustom: Bool { isRecurring && saved == nil }

    /// Turns a day of a weekly Event on or off. The last one stays.
    public mutating func toggle(_ weekday: Weekday) {
        if !weekdays.contains(weekday) {
            weekdays.insert(weekday)
        } else if weekdays.count > 1 {
            weekdays.remove(weekday)
        }
    }

    /// nil for "never" and "custom".
    var recurrence: Recurrence? {
        guard case .every(let frequency) = choice else { return nil }
        let days = frequency == .weekly ? Weekday.allCases.filter(weekdays.contains) : nil
        return normalized(
            Recurrence(frequency: frequency, interval: interval, weekdays: days, end: hasEnd ? max(end, start) : nil))
    }

    /// nil when the Event repeats as before.
    var change: EventChanges.Edit? {
        switch choice {
        case .custom: return nil
        case .never: return isRecurring ? EventChanges.Edit(repeats: false) : nil
        case .every: return recurrence == saved.map(normalized) ? nil : EventChanges.Edit(recurrence: recurrence)
        }
    }

    /// Weekly on just the weekday of the start is the same as weekly without chosen weekdays.
    private func normalized(_ rule: Recurrence) -> Recurrence {
        var rule = rule
        if rule.weekdays == [Weekday(of: start, in: calendar)] { rule.weekdays = nil }
        return rule
    }

    /// In a few words: "Every week", "Every 2 weeks", "Does not repeat".
    public var summary: String {
        switch choice {
        case .never: "Does not repeat"
        case .custom: "Repeats as set in another app"
        case .every(let frequency): Self.name(of: frequency, every: interval)
        }
    }

    public static func name(of frequency: Recurrence.Frequency, every interval: Int = 1) -> String {
        let unit = switch frequency {
        case .daily: "day"
        case .weekly: "week"
        case .monthly: "month"
        case .yearly: "year"
        }
        return interval == 1 ? "Every \(unit)" : "Every \(interval) \(unit)s"
    }
}

extension Weekday {
    init(of date: Date, in calendar: Calendar) {
        self = Weekday(calendarWeekday: calendar.component(.weekday, from: date)) ?? .monday
    }
}
