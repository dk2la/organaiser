import Foundation

/// A calendar day without a time, such as a Deadline: the same day in every time zone.
///
/// Stored and passed as `YYYY-MM-DD` text (e.g. `2026-12-31`).
public struct Day: Hashable, Comparable, Sendable, CustomStringConvertible {
    public var year: Int
    public var month: Int
    public var day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// The day `date` falls on in `timeZone`.
    public init(containing date: Date, in timeZone: TimeZone) {
        let parts = Self.calendar(in: timeZone).dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 1, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    /// Parses `YYYY-MM-DD`; nil for anything else.
    public init?(_ text: String) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2])
        else { return nil }
        self.init(year: year, month: month, day: day)
    }

    /// Whether the day exists in the Gregorian calendar (no 30 February).
    public var isValid: Bool {
        DateComponents(calendar: Self.calendar(in: .gmt), year: year, month: month, day: day).isValidDate
    }

    /// Midnight at the start of the day in `timeZone`.
    public func start(in timeZone: TimeZone) -> Date {
        let components = DateComponents(year: year, month: month, day: day)
        return Self.calendar(in: timeZone).date(from: components) ?? .distantPast
    }

    /// The day `days` days later (earlier when negative).
    public func adding(days: Int) -> Day {
        let calendar = Self.calendar(in: .gmt)
        let startDate = start(in: .gmt)
        return Day(containing: calendar.date(byAdding: .day, value: days, to: startDate) ?? startDate, in: .gmt)
    }

    /// 1 = Sunday, 2 = Monday, … (as `Calendar.firstWeekday`).
    var weekday: Int {
        Self.calendar(in: .gmt).component(.weekday, from: start(in: .gmt))
    }

    public var description: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public static func < (lhs: Day, rhs: Day) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    private static func calendar(in timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}

extension Day: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let day = Day(text) else {
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: "Expected a day as YYYY-MM-DD, got “\(text)”.")
        }
        self = day
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

extension Day: ArgumentSchemaProviding {
    /// Over MCP a day is a JSON Schema `date` string, e.g. `2026-12-31`.
    public static var argumentSchema: ArgumentSchema { .string(format: "date") }
    public static var schemaPlaceholder: Day { Day(year: 2026, month: 1, day: 1) }
}
