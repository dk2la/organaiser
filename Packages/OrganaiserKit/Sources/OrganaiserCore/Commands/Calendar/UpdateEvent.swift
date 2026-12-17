import Foundation

/// Changes an Event's details; arguments left out (nil) stay as they are. Pass empty `notes` to remove them.
/// Moving an Event to another calendar is a change of `calendarID`.
public struct UpdateEvent: Command {
    public static let name = "update_event"
    public static let summary = """
        Changes an Event's calendar, title, times, all-day flag or notes. Arguments left out stay as they are; \
        pass empty notes to remove them. Use move_event to only shift an Event in time.
        """
    public static let argumentDescriptions = [
        "event": "The Event to change: its ref as list_events returned it.",
        "calendarID": "Move the Event to this calendar (id from list_calendars).",
        "span": "For a recurring Event: thisOccurrence (default) or futureOccurrences."
    ]

    /// The Event (occurrence) to change, as `list_events` returned it.
    public var event: EventRef
    public var calendarID: String?
    public var title: String?
    public var start: Date?
    public var end: Date?
    public var isAllDay: Bool?
    public var notes: String?
    /// For a recurring Event: this occurrence only (the default) or all future ones.
    public var span: RecurrenceSpan?

    public init(
        event: EventRef,
        calendarID: String? = nil,
        title: String? = nil,
        start: Date? = nil,
        end: Date? = nil,
        isAllDay: Bool? = nil,
        notes: String? = nil,
        span: RecurrenceSpan? = nil
    ) {
        self.event = event
        self.calendarID = calendarID
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.notes = notes
        self.span = span
    }

    public func execute(in context: inout CommandContext) async throws(CommandError) -> Event {
        try await context.requireCalendarAccess()
        let existing = try await context.existingEvent(event)
        var details = existing.details
        if let calendarID { details.calendarID = calendarID }
        if let title { details.title = title }
        if let start { details.start = start }
        if let end { details.end = end }
        if let isAllDay { details.isAllDay = isAllDay }
        if let notes { details.notes = notes }
        return try await context.changeEvent(existing, to: details.validated(), span: span ?? .thisOccurrence)
    }
}

extension CommandContext {
    /// Saves new details of an existing Event after checking that both its calendar and the target
    /// calendar are writable. Changes nothing (and logs nothing) when the details are the same.
    mutating func changeEvent(
        _ existing: Event, to details: EventDetails, span: RecurrenceSpan
    ) async throws(CommandError) -> Event {
        _ = try await writableCalendar(existing.calendarID)
        if details.calendarID != existing.calendarID { _ = try await writableCalendar(details.calendarID) }
        guard details != existing.details else { return existing }
        return try await saveEvent(details, to: existing.ref, span: span)
    }
}
