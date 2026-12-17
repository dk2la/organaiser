import Foundation

/// The Events of all the user's calendars that overlap a time range, earliest first.
/// Tasks are never Events and never appear here.
public struct ListEvents: Query {
    public static let name = "list_events"
    public static let summary = """
        List the Events of all the user's calendars that overlap a time range (at most four years), \
        earliest first. Tasks are not Events and never appear here.
        """
    public static let argumentDescriptions = [
        "start": "The start of the range, ISO 8601 with a time zone, e.g. 2026-12-14T00:00:00+03:00.",
        "end": "The end of the range (exclusive), after start, ISO 8601 with a time zone."
    ]

    /// EventKit answers ranges of up to four years.
    static let maximumRange: TimeInterval = 4 * 365 * 24 * 3600

    public var start: Date
    public var end: Date

    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }

    public func execute(in context: inout CommandContext) async throws(CommandError) -> [Event] {
        guard end > start else {
            throw .validation(field: "end", message: "The end of the range must be after its start.")
        }
        guard end.timeIntervalSince(start) <= Self.maximumRange else {
            throw .validation(field: "end", message: "The range can be at most four years long.")
        }
        try await context.requireCalendarAccess()
        let events: [Event]
        do {
            events = try await context.calendar.events(in: DateInterval(start: start, end: end))
        } catch {
            throw .calendarFailed(error.localizedDescription)
        }
        return events.sorted {
            ($0.start, $0.end, $0.title, $0.ref.eventID) < ($1.start, $1.end, $1.title, $1.ref.eventID)
        }
    }
}
