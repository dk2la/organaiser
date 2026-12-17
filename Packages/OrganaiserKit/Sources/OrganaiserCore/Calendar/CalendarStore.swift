import Foundation

/// The calendar boundary: the user's external calendars, reached through EventKit in the apps
/// (`EventKitCalendarStore`) and through `InMemoryCalendarStore` in tests and previews.
/// Commands reach it through `CommandContext.calendar`; only the UI asks for access.
public protocol CalendarStore: Sendable {
    /// Whether Organaiser may read the user's calendars right now.
    func authorization() async -> CalendarAuthorization
    /// Shows the system permission prompt if the user has not answered it yet; returns the result.
    func requestAccess() async throws -> CalendarAuthorization
    /// All calendars of the user.
    func calendars() async throws -> [CalendarInfo]
    /// The calendar the user chose for new Events (system setting), or nil when there is none.
    func defaultCalendarID() async throws -> String?
    /// Every Event occurrence that overlaps `interval`, from all calendars, in no particular order.
    func events(in interval: DateInterval) async throws -> [Event]
    /// The Event occurrence `ref` points to, or nil when it no longer exists.
    func event(_ ref: EventRef) async throws -> Event?
    /// The Event with the calendar server's identifier `externalID` (`Event.externalID`), or nil when there
    /// is none on this device. For a recurring Event, its first occurrence.
    func event(externalID: String) async throws -> Event?
    /// Creates an Event (`ref` nil) or changes the one `ref` points to, and returns it as saved.
    /// For an occurrence of a recurring Event, `span` says whether the change applies to this
    /// occurrence only or to it and all future ones.
    func save(_ details: EventDetails, to ref: EventRef?, span: RecurrenceSpan) async throws -> Event
    /// Deletes the Event occurrence `ref` points to (and, with `.futureOccurrences`, all later ones).
    func delete(_ ref: EventRef, span: RecurrenceSpan) async throws
    /// Yields whenever the calendars may have changed (also from other apps); re-query what is shown.
    func changes() -> AsyncStream<Void>
}

/// Whether Organaiser may read the user's calendars.
public enum CalendarAuthorization: String, Hashable, Codable, Sendable {
    /// The user has not been asked yet.
    case notDetermined
    /// The user said no (or granted only write access, which cannot read Events).
    case denied
    /// A device policy (e.g. Screen Time) forbids access.
    case restricted
    case granted
}
