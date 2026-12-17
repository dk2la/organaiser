import Foundation

/// Changes an Event's details; arguments left out (nil) stay as they are. Pass empty `notes` to remove them.
/// Moving an Event to another calendar is a change of `calendarID`.
public struct UpdateEvent: Command {
    public static let name = "update_event"
    public static let summary = """
        Changes an Event's calendar, title, times, all-day flag, notes or how it repeats. Arguments left out stay \
        as they are; pass empty notes to remove them. Use move_event to only shift an Event in time. For an \
        occurrence of a recurring Event, span says whether the change applies to this occurrence only or to it and \
        all future ones; a change to how the Event repeats always applies to all future occurrences.
        """
    public static let argumentDescriptions = [
        "event": "The Event to change: its ref as list_events returned it.",
        "calendarID": "Move the Event to this calendar (id from list_calendars).",
        "span": "For a recurring Event: thisOccurrence (default) or futureOccurrences.",
        "recurrence": """
            Makes the Event repeat, or changes how it repeats (from this occurrence on): frequency daily, weekly, \
            monthly or yearly; interval (default 1); weekdays (weekly only); end (default never).
            """,
        "repeats": "Pass false to stop the Event repeating from this occurrence on (earlier occurrences stay)."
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
    /// A new way the Event repeats; applies to this and all future occurrences.
    public var recurrence: Recurrence?
    /// False stops the Event repeating from this occurrence on.
    public var repeats: Bool?

    public init(
        event: EventRef,
        calendarID: String? = nil,
        title: String? = nil,
        start: Date? = nil,
        end: Date? = nil,
        isAllDay: Bool? = nil,
        notes: String? = nil,
        span: RecurrenceSpan? = nil,
        recurrence: Recurrence? = nil,
        repeats: Bool? = nil
    ) {
        self.event = event
        self.calendarID = calendarID
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.notes = notes
        self.span = span
        self.recurrence = recurrence
        self.repeats = repeats
    }

    public func execute(in context: inout CommandContext) async throws(CommandError) -> Event {
        if repeats == true && recurrence == nil {
            throw .validation(
                field: "repeats", message: "To make an Event repeat, pass a recurrence instead of repeats."
            )
        }
        try await context.requireCalendarAccess()
        let existing = try await context.existingEvent(event)
        var details = existing.details
        if let calendarID { details.calendarID = calendarID }
        if let title { details.title = title }
        if let start { details.start = start }
        if let end { details.end = end }
        if let isAllDay { details.isAllDay = isAllDay }
        if let notes { details.notes = notes }
        if let recurrence { details.recurrence = recurrence }
        if repeats == false { details.recurrence = nil }
        return try await context.changeEvent(existing, to: details.validated(), span: span ?? .thisOccurrence)
    }
}

extension CommandContext {
    /// Saves new details of an existing Event after checking that both its calendar and the target
    /// calendar are writable. Changes nothing (and logs nothing) when the details are the same. A change to
    /// how a recurring Event repeats applies to all future occurrences, whatever `span` says.
    mutating func changeEvent(
        _ existing: Event, to details: EventDetails, span: RecurrenceSpan
    ) async throws(CommandError) -> Event {
        _ = try await writableCalendar(existing.calendarID)
        if details.calendarID != existing.calendarID { _ = try await writableCalendar(details.calendarID) }
        guard details != existing.details else { return existing }
        let span = existing.isRecurring && details.recurrence != existing.recurrence ? .futureOccurrences : span
        return try await saveEvent(details, to: existing.ref, span: span)
    }
}
