import OrganaiserCore

/// The composition root shared by both apps: picks the adapters behind the command layer.
enum AppDependencies {
    /// The user's calendars through EventKit. One per app: the command layer reads Events through it,
    /// and the Calendar screen uses it to ask for access and to hear about changes.
    static let calendarStore: any CalendarStore = EventKitCalendarStore()

    /// The command layer the app runs on. Tracker data stays in memory until CloudKit sync lands (#7).
    static func makeCommandLayer() -> CommandLayer {
        CommandLayer(store: InMemoryTrackerStore(), calendar: calendarStore, clock: SystemWallClock())
    }
}
