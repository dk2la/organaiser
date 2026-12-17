#if canImport(EventKit)
import CoreGraphics
import EventKit
import Foundation

/// The production calendar store: the user's calendars through EventKit (iCloud, Google through the
/// system account, …). Not unit-tested: it needs a real calendar permission (see the EventKit research
/// notes); keep it a thin mapping.
public actor EventKitCalendarStore: CalendarStore {
    /// One long-lived store: creating one is expensive.
    private let store = EKEventStore()

    public init() {}

    public func authorization() async -> CalendarAuthorization {
        Self.currentAuthorization()
    }

    public func requestAccess() async throws -> CalendarAuthorization {
        guard Self.currentAuthorization() == .notDetermined else { return Self.currentAuthorization() }
        let granted: Bool = try await withCheckedThrowingContinuation { continuation in
            store.requestFullAccessToEvents { granted, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: granted)
                }
            }
        }
        // A store created before access was granted sees no calendars until it is reset.
        if granted { store.reset() }
        return Self.currentAuthorization()
    }

    public func calendars() async throws -> [CalendarInfo] {
        store.calendars(for: .event).map { calendar in
            CalendarInfo(
                id: calendar.calendarIdentifier,
                title: calendar.title,
                color: Self.color(of: calendar.cgColor),
                isWritable: calendar.allowsContentModifications
            )
        }
    }

    public func events(in interval: DateInterval) async throws -> [Event] {
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: nil)
        return store.events(matching: predicate).map { event in
            Event(
                ref: EventRef(
                    eventID: event.eventIdentifier ?? "",
                    occurrenceDate: event.hasRecurrenceRules || event.isDetached ? event.occurrenceDate : nil
                ),
                calendarID: event.calendar?.calendarIdentifier ?? "",
                title: event.title ?? "",
                start: event.startDate,
                end: event.endDate,
                isAllDay: event.isAllDay,
                notes: event.notes,
                isRecurring: event.hasRecurrenceRules || event.isDetached
            )
        }
    }

    /// Fed by `EKEventStoreChanged`, which EventKit posts for changes from any app.
    public nonisolated func changes() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let observer = NotificationObserver(name: .EKEventStoreChanged) { continuation.yield() }
        continuation.onTermination = { _ in observer.cancel() }
        return stream
    }

    private static func currentAuthorization() -> CalendarAuthorization {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: .notDetermined
        case .restricted: .restricted
        // Write-only access cannot read Events, so for the Calendar it is the same as denied.
        default: .denied
        }
    }

    private static func color(of cgColor: CGColor?) -> CalendarColor {
        guard
            let cgColor,
            let sRGB = CGColorSpace(name: CGColorSpace.sRGB),
            let converted = cgColor.converted(to: sRGB, intent: .defaultIntent, options: nil),
            let components = converted.components,
            components.count >= 3
        else { return .gray }
        return CalendarColor(
            red: Double(components[0]),
            green: Double(components[1]),
            blue: Double(components[2]),
            alpha: Double(converted.alpha)
        )
    }
}

/// Holds a `NotificationCenter` observation until cancelled.
private final class NotificationObserver: @unchecked Sendable {
    // Written once in init, read once in cancel; NotificationCenter is thread-safe.
    private let token: any NSObjectProtocol

    init(name: Notification.Name, action: @escaping @Sendable () -> Void) {
        token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in action() }
    }

    func cancel() {
        NotificationCenter.default.removeObserver(token)
    }
}
#endif
