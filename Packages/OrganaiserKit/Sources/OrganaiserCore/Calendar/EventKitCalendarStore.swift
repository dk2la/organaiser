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

    public func defaultCalendarID() async throws -> String? {
        store.defaultCalendarForNewEvents?.calendarIdentifier
    }

    public func events(in interval: DateInterval) async throws -> [Event] {
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: nil)
        return store.events(matching: predicate).map(Self.event(from:))
    }

    public func event(_ ref: EventRef) async throws -> Event? {
        storedEvent(ref).map(Self.event(from:))
    }

    public func event(externalID: String) async throws -> Event? {
        // Several items can share an external identifier (duplicates, or the occurrences of a series);
        // take the earliest Event.
        store.calendarItems(withExternalIdentifier: externalID)
            .compactMap { $0 as? EKEvent }
            .min { $0.startDate < $1.startDate }
            .map(Self.event(from:))
    }

    public func save(_ details: EventDetails, to ref: EventRef?, span: RecurrenceSpan) async throws -> Event {
        let event: EKEvent
        if let ref {
            guard let found = storedEvent(ref) else { throw EventKitCalendarError.eventNotFound }
            event = found
        } else {
            event = EKEvent(eventStore: store)
        }
        guard let calendar = store.calendar(withIdentifier: details.calendarID) else {
            throw EventKitCalendarError.calendarNotFound
        }
        event.calendar = calendar
        event.title = details.title
        event.isAllDay = details.isAllDay
        event.startDate = details.start
        event.endDate = details.end
        event.notes = details.notes
        event.url = details.url
        var span = span
        // Rules Organaiser cannot show (recurrence nil) are left alone unless the user sets a new rule.
        if details.recurrence != Self.recurrence(of: event) {
            event.recurrenceRules = details.recurrence.map { [Self.rule(for: $0)] }
            // A rule change applies to this and all future occurrences (with `.thisEvent` it would detach one).
            span = .futureOccurrences
        }
        try store.save(event, span: span.ekSpan, commit: true)
        return Self.event(from: event)
    }

    public func delete(_ ref: EventRef, span: RecurrenceSpan) async throws {
        guard let event = storedEvent(ref) else { throw EventKitCalendarError.eventNotFound }
        try store.remove(event, span: span.ekSpan, commit: true)
    }

    /// Fed by `EKEventStoreChanged`, which EventKit posts for changes from any app.
    public nonisolated func changes() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let observer = NotificationObserver(name: .EKEventStoreChanged) { continuation.yield() }
        continuation.onTermination = { _ in observer.cancel() }
        return stream
    }

    /// The `EKEvent` for `ref`. `event(withIdentifier:)` returns the first occurrence of a recurring
    /// Event, so an occurrence is looked up around its original start and matched by identifier and date.
    private func storedEvent(_ ref: EventRef) -> EKEvent? {
        guard let occurrenceDate = ref.occurrenceDate else {
            return store.event(withIdentifier: ref.eventID)
        }
        // A moved occurrence keeps its original occurrence date; look a few weeks around it.
        let window: TimeInterval = 31 * 24 * 3600
        let predicate = store.predicateForEvents(
            withStart: occurrenceDate.addingTimeInterval(-window),
            end: occurrenceDate.addingTimeInterval(window),
            calendars: nil
        )
        return store.events(matching: predicate).first { event in
            event.eventIdentifier == ref.eventID && event.occurrenceDate == occurrenceDate
        }
    }

    private static func event(from event: EKEvent) -> Event {
        let isRecurring = event.hasRecurrenceRules || event.isDetached
        return Event(
            ref: EventRef(
                eventID: event.eventIdentifier ?? "", occurrenceDate: isRecurring ? event.occurrenceDate : nil
            ),
            calendarID: event.calendar?.calendarIdentifier ?? "",
            title: event.title ?? "",
            start: event.startDate,
            end: event.endDate,
            isAllDay: event.isAllDay,
            notes: event.notes,
            isRecurring: isRecurring,
            recurrence: recurrence(of: event),
            url: event.url,
            externalID: event.calendarItemExternalIdentifier
        )
    }

    /// The Event's rule as a `Recurrence`, or nil when it has none or one Organaiser cannot show
    /// (several rules, a count, positions such as "last Friday", days of the month or year, …).
    private static func recurrence(of event: EKEvent) -> Recurrence? {
        guard let rules = event.recurrenceRules, rules.count == 1, let rule = rules.first,
              rule.daysOfTheMonth == nil, rule.monthsOfTheYear == nil, rule.weeksOfTheYear == nil,
              rule.daysOfTheYear == nil, rule.setPositions == nil,
              rule.recurrenceEnd?.occurrenceCount ?? 0 == 0 else { return nil }
        let frequency: Recurrence.Frequency
        switch rule.frequency {
        case .daily: frequency = .daily
        case .weekly: frequency = .weekly
        case .monthly: frequency = .monthly
        case .yearly: frequency = .yearly
        @unknown default: return nil
        }
        var weekdays: [Weekday]?
        if let days = rule.daysOfTheWeek {
            guard frequency == .weekly, days.allSatisfy({ $0.weekNumber == 0 }) else { return nil }
            let mapped = days.compactMap { Weekday(calendarWeekday: $0.dayOfTheWeek.rawValue) }
            weekdays = Weekday.allCases.filter(mapped.contains)
        }
        return Recurrence(
            frequency: frequency, interval: rule.interval, weekdays: weekdays, end: rule.recurrenceEnd?.endDate
        )
    }

    private static func rule(for recurrence: Recurrence) -> EKRecurrenceRule {
        let frequency: EKRecurrenceFrequency = switch recurrence.frequency {
        case .daily: .daily
        case .weekly: .weekly
        case .monthly: .monthly
        case .yearly: .yearly
        }
        let days = recurrence.weekdays?.compactMap { weekday in
            EKWeekday(rawValue: weekday.calendarWeekday).map { EKRecurrenceDayOfWeek($0) }
        }
        return EKRecurrenceRule(
            recurrenceWith: frequency, interval: recurrence.interval, daysOfTheWeek: days, daysOfTheMonth: nil,
            monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil,
            end: recurrence.end.map { EKRecurrenceEnd(end: $0) }
        )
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

/// Errors of the EventKit adapter beyond EventKit's own `EKError`s.
enum EventKitCalendarError: Error, LocalizedError {
    case eventNotFound
    case calendarNotFound

    var errorDescription: String? {
        switch self {
        case .eventNotFound: "The Event no longer exists."
        case .calendarNotFound: "The calendar no longer exists."
        }
    }
}

extension RecurrenceSpan {
    var ekSpan: EKSpan {
        switch self {
        case .thisOccurrence: .thisEvent
        case .futureOccurrences: .futureEvents
        }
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
