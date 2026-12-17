import Foundation

/// Creates an Event in one of the user's writable calendars.
public struct CreateEvent: Command, Hashable {
    public static let name = "create_event"
    public static let summary = """
        Creates an Event in one of the user's calendars. Get calendar IDs from list_calendars; read-only \
        calendars are refused. For an all-day Event, start and end are midnights (end = the day after the last day).
        """
    public static let argumentDescriptions = [
        "calendarID": "The calendar's id from list_calendars; omit for the user's default calendar for new Events.",
        "title": "The Event's title (required).",
        "start": "When the Event starts.",
        "end": "When the Event ends; must be after start.",
        "isAllDay": "True for an all-day Event. Default false.",
        "notes": "Optional notes.",
        "recurrence": """
            Makes the Event repeat from its start: frequency daily, weekly, monthly or yearly; interval (every N \
            periods, default 1); weekdays (weekly only, e.g. ["monday", "thursday"]; default the start's weekday); \
            end (no occurrence starts after it; default never). Leave out for a one-off Event.
            """
    ]

    /// The calendar to put the Event in (`CalendarInfo.id` from `list_calendars`); nil for the
    /// user's default calendar for new Events.
    public var calendarID: String?
    public var title: String
    public var start: Date
    /// The end; for an all-day Event, midnight after its last day.
    public var end: Date
    public var isAllDay: Bool
    public var notes: String?
    /// How the Event repeats; nil for a one-off Event.
    public var recurrence: Recurrence?

    public init(
        calendarID: String?,
        title: String,
        start: Date,
        end: Date,
        isAllDay: Bool = false,
        notes: String? = nil,
        recurrence: Recurrence? = nil
    ) {
        self.calendarID = calendarID
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.notes = notes
        self.recurrence = recurrence
    }

    /// `isAllDay` may be left out (false).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        calendarID = try container.decodeIfPresent(String.self, forKey: .calendarID)
        title = try container.decode(String.self, forKey: .title)
        start = try container.decode(Date.self, forKey: .start)
        end = try container.decode(Date.self, forKey: .end)
        isAllDay = try container.decodeIfPresent(Bool.self, forKey: .isAllDay) ?? false
        notes = try container.decodeIfPresent(String.self, forKey: .notes)
        recurrence = try container.decodeIfPresent(Recurrence.self, forKey: .recurrence)
    }

    public func execute(in context: inout CommandContext) async throws(CommandError) -> Event {
        var details = try EventDetails(
            calendarID: calendarID ?? "", title: title, start: start, end: end, isAllDay: isAllDay, notes: notes,
            recurrence: recurrence
        ).validated()
        try await context.requireCalendarAccess()
        if let calendarID {
            _ = try await context.writableCalendar(calendarID)
        } else {
            details.calendarID = try await context.calendarForNewEvents().id
        }
        return try await context.saveEvent(details, to: nil)
    }
}

extension EventDetails {
    /// The details with title and notes trimmed (empty notes become nil) and weekdays in order; throws
    /// when the title is empty, the Event ends before it starts or its recurrence is invalid.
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
        result.recurrence = try recurrence?.validated(startingAt: start)
        return result
    }
}

extension Recurrence {
    /// The recurrence with its weekdays in order (Monday first) and without repeats; throws when it
    /// cannot produce occurrences of an Event starting at `start`.
    func validated(startingAt start: Date) throws(CommandError) -> Recurrence {
        guard interval >= 1 else {
            throw .validation(
                field: "recurrence", message: "An Event repeats at least every 1 day, week, month or year."
            )
        }
        var result = self
        if let weekdays {
            guard frequency == .weekly else {
                throw .validation(field: "recurrence", message: "Only a weekly Event repeats on chosen weekdays.")
            }
            guard !weekdays.isEmpty else {
                throw .validation(field: "recurrence", message: "Choose at least one weekday for a weekly Event.")
            }
            result.weekdays = Weekday.allCases.filter(weekdays.contains)
        }
        if let end, end < start {
            throw .validation(field: "recurrence", message: "A recurring Event must end repeating after it starts.")
        }
        return result
    }
}
