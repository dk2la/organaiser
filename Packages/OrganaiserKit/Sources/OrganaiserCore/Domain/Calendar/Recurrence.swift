import Foundation

/// How a recurring Event repeats, e.g. every day, every week on Monday and Thursday, or every month.
/// The first occurrence is the Event's start; the others keep its time of day and duration.
public struct Recurrence: Hashable, Codable, Sendable {
    public enum Frequency: String, Hashable, Codable, Sendable, CaseIterable, ArgumentSchemaProviding {
        case daily
        case weekly
        /// On the day of the month of the first occurrence (months without that day are skipped).
        case monthly
        case yearly
    }

    public var frequency: Frequency
    /// Every `interval` days, weeks, months or years; at least 1.
    public var interval: Int
    /// For a weekly Event: the days of the week it happens on; nil means the weekday of its start.
    public var weekdays: [Weekday]?
    /// No occurrence starts after this moment; nil repeats forever.
    public var end: Date?

    public init(frequency: Frequency, interval: Int = 1, weekdays: [Weekday]? = nil, end: Date? = nil) {
        self.frequency = frequency
        self.interval = interval
        self.weekdays = weekdays
        self.end = end
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        frequency = try container.decode(Frequency.self, forKey: .frequency)
        interval = try container.decodeIfPresent(Int.self, forKey: .interval) ?? 1
        weekdays = try container.decodeIfPresent([Weekday].self, forKey: .weekdays)
        end = try container.decodeIfPresent(Date.self, forKey: .end)
    }
}

/// A day of the week.
public enum Weekday: String, Hashable, Codable, Sendable, CaseIterable, ArgumentSchemaProviding {
    case monday, tuesday, wednesday, thursday, friday, saturday, sunday

    /// The weekday number Foundation's `Calendar` uses (1 = Sunday … 7 = Saturday).
    public var calendarWeekday: Int {
        switch self {
        case .sunday: 1
        case .monday: 2
        case .tuesday: 3
        case .wednesday: 4
        case .thursday: 5
        case .friday: 6
        case .saturday: 7
        }
    }

    public init?(calendarWeekday: Int) {
        guard let found = Self.allCases.first(where: { $0.calendarWeekday == calendarWeekday }) else { return nil }
        self = found
    }
}

extension Recurrence {
    /// The starts of the occurrences of an Event that first starts at `first`, in order, up to (not
    /// including) `limit`. `calendar` gives the time zone for days, weeks and months.
    func occurrenceStarts(from first: Date, before limit: Date, in calendar: Calendar) -> [Date] {
        let last = min(limit, end.map { $0.addingTimeInterval(1) } ?? limit)
        let step = max(interval, 1)
        // A week's chosen days can lie up to six days before its shifted first occurrence.
        let lookBack: TimeInterval = frequency == .weekly && weekdays?.isEmpty == false ? 7 * 24 * 3600 : 0
        var result: [Date] = []
        // The cap guards against endless loops; real ranges are at most a few years.
        for period in 0..<100_000 {
            guard let periodStart = calendar.date(byAdding: unit, value: period * step, to: first),
                  periodStart.addingTimeInterval(-lookBack) < last else { break }
            result += starts(in: periodStart, first: first, calendar: calendar).filter { $0 >= first && $0 < last }
        }
        return result
    }

    private var unit: Calendar.Component {
        switch frequency {
        case .daily: .day
        case .weekly: .weekOfYear
        case .monthly: .month
        case .yearly: .year
        }
    }

    /// The occurrence starts in the day, week, month or year that begins at `periodStart` (the first
    /// occurrence shifted by whole periods), sorted.
    private func starts(in periodStart: Date, first: Date, calendar: Calendar) -> [Date] {
        switch frequency {
        case .daily:
            return [periodStart]
        case .weekly:
            guard let weekdays, !weekdays.isEmpty else { return [periodStart] }
            // The chosen days of the week (Monday first) that contains `periodStart`, at the same time.
            let daysSinceMonday = (calendar.component(.weekday, from: periodStart) + 5) % 7
            return weekdays.compactMap { weekday in
                let daysFromMonday = (weekday.calendarWeekday + 5) % 7
                return calendar.date(byAdding: .day, value: daysFromMonday - daysSinceMonday, to: periodStart)
            }
            .sorted()
        case .monthly, .yearly:
            // `date(byAdding:)` turns 31 March + 1 month into 30 April; such a month has no occurrence.
            let sameDay = calendar.component(.day, from: periodStart) == calendar.component(.day, from: first)
            return sameDay ? [periodStart] : []
        }
    }
}
