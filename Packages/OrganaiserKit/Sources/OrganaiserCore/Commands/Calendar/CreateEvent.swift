import Foundation

/// Creates an Event in one of the user's writable calendars.
public struct CreateEvent: Command {
    public static let name = "create_event"
    public static let summary = """
        Creates an Event in one of the user's calendars. Get calendar IDs from list_calendars; read-only \
        calendars are refused. For an all-day Event, start and end are midnights (end = the day after the last day).
        """
    public static let argumentDescriptions = [
        "calendarID": "The calendar's id from list_calendars.",
        "title": "The Event's title (required).",
        "start": "When the Event starts.",
        "end": "When the Event ends; must be after start.",
        "isAllDay": "True for an all-day Event. Default false.",
        "notes": "Optional notes."
    ]

    /// The calendar to put the Event in (`CalendarInfo.id` from `list_calendars`).
    public var calendarID: String
    public var title: String
    public var start: Date
    /// The end; for an all-day Event, midnight after its last day.
    public var end: Date
    public var isAllDay: Bool
    public var notes: String?

    public init(
        calendarID: String, title: String, start: Date, end: Date, isAllDay: Bool = false, notes: String? = nil
    ) {
        self.calendarID = calendarID
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.notes = notes
    }

    public func execute(in context: inout CommandContext) async throws(CommandError) -> Event {
        let details = try EventDetails(
            calendarID: calendarID, title: title, start: start, end: end, isAllDay: isAllDay, notes: notes
        ).validated()
        try await context.requireCalendarAccess()
        _ = try await context.writableCalendar(calendarID)
        return try await context.saveEvent(details, to: nil)
    }
}

extension EventDetails {
    /// The details with title and notes trimmed (empty notes become nil); throws when the title is
    /// empty or the Event ends before it starts.
    func validated() throws(CommandError) -> EventDetails {
        var result = self
        result.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.title.isEmpty else {
            throw .validation(field: "title", message: "An Event needs a title.")
        }
        guard end > start else {
            throw .validation(field: "end", message: "An Event must end after it starts.")
        }
        let trimmedNotes = notes?.trimmingCharacters(in: .whitespacesAndNewlines)
        result.notes = trimmedNotes?.isEmpty == false ? trimmedNotes : nil
        return result
    }
}
