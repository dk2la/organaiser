import Foundation

/// Deletes an Event from the user's calendar.
public struct DeleteEvent: Command {
    public static let name = "delete_event"

    /// The Event (occurrence) to delete, as `list_events` returned it.
    public var event: EventRef
    /// For a recurring Event: this occurrence only (the default) or it and all future ones.
    public var span: RecurrenceSpan?

    public init(event: EventRef, span: RecurrenceSpan? = nil) {
        self.event = event
        self.span = span
    }

    public func execute(in context: inout CommandContext) async throws(CommandError) {
        try await context.requireCalendarAccess()
        let existing = try await context.existingEvent(event)
        _ = try await context.writableCalendar(existing.calendarID)
        try await context.deleteEvent(event, span: span ?? .thisOccurrence)
    }
}
