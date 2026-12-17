import Foundation

/// Moves an Event to a new start and keeps its duration, e.g. after drag and drop in the week view.
public struct MoveEvent: Command {
    public static let name = "move_event"

    /// The Event (occurrence) to move, as `list_events` returned it.
    public var event: EventRef
    public var start: Date
    /// For a recurring Event: this occurrence only (the default) or all future ones.
    public var span: RecurrenceSpan?

    public init(event: EventRef, start: Date, span: RecurrenceSpan? = nil) {
        self.event = event
        self.start = start
        self.span = span
    }

    public func execute(in context: inout CommandContext) async throws(CommandError) -> Event {
        try await context.requireCalendarAccess()
        let existing = try await context.existingEvent(event)
        var details = existing.details
        details.start = start
        details.end = start.addingTimeInterval(existing.end.timeIntervalSince(existing.start))
        return try await context.changeEvent(existing, to: details, span: span ?? .thisOccurrence)
    }
}
