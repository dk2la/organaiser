import Foundation

/// Reserves time to work on a Task: creates an Event with the Task's title in a writable calendar and links
/// the two. The Task keeps a link to the Event (`Task.eventLinks`); the Event links back through its URL and
/// notes (`TaskLink`). Afterwards they are independent: changing one never changes the other.
public struct ScheduleTask: Command {
    public static let name = "schedule_task"
    public static let summary = """
        Schedule a Task: create an Event with the Task's title in one of the user's calendars, to reserve time to \
        work on it. The Task links to the Event and the Event links back to the Task; afterwards they are \
        independent (moving the Event does not change the Task). Get calendar IDs from list_calendars; read-only \
        calendars are refused. A Task can be scheduled more than once.
        """
    public static let argumentDescriptions = [
        "task": "The Task key (e.g. T-3) or the Task id.",
        "calendarID": "The calendar's id from list_calendars.",
        "start": "When the Event starts.",
        "end": "When the Event ends; must be after start."
    ]

    public var task: String
    /// The calendar to put the Event in (`CalendarInfo.id` from `list_calendars`).
    public var calendarID: String
    public var start: Date
    public var end: Date

    public init(task: String, calendarID: String, start: Date, end: Date) {
        self.task = task
        self.calendarID = calendarID
        self.start = start
        self.end = end
    }

    public func execute(in context: inout CommandContext) async throws(CommandError) -> ScheduledTask {
        var scheduled = try context.state.task(referencedBy: task)
        let details = try EventDetails(
            calendarID: calendarID, title: scheduled.title, start: start, end: end,
            notes: TaskLink.notesLine(for: scheduled), url: TaskLink.url(for: scheduled.id)
        ).validated()
        try await context.requireCalendarAccess()
        _ = try await context.writableCalendar(calendarID)
        let event = try await context.saveEvent(details, to: nil)
        scheduled.eventLinks = (scheduled.eventLinks ?? []) + [EventLink(to: event)]
        context.state.tasks[scheduled.id] = scheduled
        return ScheduledTask(task: scheduled, event: event)
    }
}

/// What `ScheduleTask` returns: the Task with its new link and the Event made for it.
public struct ScheduledTask: Hashable, Codable, Sendable {
    public var task: Task
    public var event: Event
}
