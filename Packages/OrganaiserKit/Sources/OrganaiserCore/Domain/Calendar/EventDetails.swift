import Foundation

/// What the user sets on an Event: everything except its identity. Used to create or change an Event
/// through the calendar boundary.
public struct EventDetails: Hashable, Codable, Sendable {
    /// The calendar the Event goes into (`CalendarInfo.id`).
    public var calendarID: String
    public var title: String
    public var start: Date
    /// The end; for an all-day Event, midnight after its last day.
    public var end: Date
    public var isAllDay: Bool
    public var notes: String?
    /// How the Event repeats; nil for an Event that does not (or whose rule Organaiser cannot show).
    public var recurrence: Recurrence?
    /// A link stored with the Event, e.g. back to the Task it was scheduled for; nil for none.
    public var url: URL?

    public init(
        calendarID: String,
        title: String,
        start: Date,
        end: Date,
        isAllDay: Bool = false,
        notes: String? = nil,
        recurrence: Recurrence? = nil,
        url: URL? = nil
    ) {
        self.calendarID = calendarID
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.notes = notes
        self.recurrence = recurrence
        self.url = url
    }
}

extension Event {
    /// The Event's details, e.g. to change some of them and save the Event again.
    public var details: EventDetails {
        EventDetails(
            calendarID: calendarID, title: title, start: start, end: end, isAllDay: isAllDay, notes: notes,
            recurrence: recurrence, url: url
        )
    }
}

/// Which occurrences of a recurring Event a change or deletion applies to. Ignored for an Event
/// that does not recur. A change to how an Event repeats always applies to all future occurrences.
public enum RecurrenceSpan: String, Hashable, Codable, Sendable, CaseIterable, ArgumentSchemaProviding {
    /// Only this occurrence (EventKit detaches it from the series).
    case thisOccurrence
    /// This occurrence and all future ones (EventKit splits the series).
    case futureOccurrences
}
