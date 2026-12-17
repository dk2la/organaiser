import Foundation

/// An Event as read from the user's external calendar through the calendar boundary. Events are not
/// stored in the Tracker: the external calendar is their source of truth.
public struct Event: Identifiable, Hashable, Codable, Sendable {
    /// Which Event (and, for a recurring Event, which occurrence) this is.
    public var ref: EventRef
    /// The calendar the Event is in (`CalendarInfo.id`).
    public var calendarID: String
    public var title: String
    public var start: Date
    /// The end; for an all-day Event, midnight after its last day.
    public var end: Date
    public var isAllDay: Bool
    public var notes: String?
    /// True for an occurrence of a recurring Event.
    public var isRecurring: Bool
    /// How the Event repeats; nil when it does not, or when its rule is one Organaiser cannot show
    /// (e.g. "the last Friday of every month", set in another app; `isRecurring` is still true then).
    public var recurrence: Recurrence?
    /// A link stored with the Event (EventKit's `url`), e.g. back to the Task it was scheduled for
    /// (`TaskLink`); nil when it has none.
    public var url: URL?
    /// The identifier the calendar server gives the Event (EventKit's `calendarItemExternalIdentifier`): the
    /// same on every device, unlike `ref.eventID`, so a Task synced to another device still finds its Event.
    /// Nil when the calendar has not given one.
    public var externalID: String?

    public init(
        ref: EventRef,
        calendarID: String,
        title: String,
        start: Date,
        end: Date,
        isAllDay: Bool = false,
        notes: String? = nil,
        isRecurring: Bool = false,
        recurrence: Recurrence? = nil,
        url: URL? = nil,
        externalID: String? = nil
    ) {
        self.ref = ref
        self.calendarID = calendarID
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.notes = notes
        self.isRecurring = isRecurring
        self.recurrence = recurrence
        self.url = url
        self.externalID = externalID
    }

    public var id: EventRef { ref }
}

/// Identifies one Event occurrence on this device: the EventKit `eventIdentifier` (shared by all
/// occurrences of a recurring Event) plus the occurrence's original start (`occurrenceDate`).
public struct EventRef: Hashable, Codable, Sendable {
    public var eventID: String
    /// The original start of this occurrence; nil for an Event that does not recur.
    public var occurrenceDate: Date?

    public init(eventID: String, occurrenceDate: Date? = nil) {
        self.eventID = eventID
        self.occurrenceDate = occurrenceDate
    }
}
