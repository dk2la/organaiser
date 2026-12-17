/// The user's calendars, sorted by title.
public struct ListCalendars: Query {
    public static let name = "list_calendars"
    public static let summary = "List the user's calendars (iCloud, Google and others on this device), sorted by title."

    public init() {}

    public func execute(in context: inout CommandContext) async throws(CommandError) -> [CalendarInfo] {
        try await context.requireCalendarAccess()
        let calendars: [CalendarInfo]
        do {
            calendars = try await context.calendar.calendars()
        } catch {
            throw .calendarFailed(error.localizedDescription)
        }
        return calendars.sorted {
            ($0.title.localizedLowercase, $0.id) < ($1.title.localizedLowercase, $1.id)
        }
    }
}
