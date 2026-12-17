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
    /// Every Event occurrence that overlaps `interval`, from all calendars, in no particular order.
    func events(in interval: DateInterval) async throws -> [Event]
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
