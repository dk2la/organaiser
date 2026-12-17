import Foundation

/// A calendar store in memory, for tests and previews. Holds Event occurrences as given
/// (it does not expand recurrence rules). New Events get the identifiers `event-1`, `event-2`, …
public actor InMemoryCalendarStore: CalendarStore {
    private var authorizationState: CalendarAuthorization
    /// What `requestAccess` answers when access is not determined yet.
    private var answerToRequest: CalendarAuthorization
    private var storedCalendars: [CalendarInfo]
    private var storedEvents: [Event]
    private var nextError: (any Error)?
    private var createdCount = 0
    private var observers: [UUID: AsyncStream<Void>.Continuation] = [:]

    public init(
        authorization: CalendarAuthorization = .granted,
        answerToRequest: CalendarAuthorization = .granted,
        calendars: [CalendarInfo] = [],
        events: [Event] = []
    ) {
        authorizationState = authorization
        self.answerToRequest = answerToRequest
        storedCalendars = calendars
        storedEvents = events
    }

    public func authorization() async -> CalendarAuthorization {
        authorizationState
    }

    public func requestAccess() async throws -> CalendarAuthorization {
        try throwIfFailing()
        if authorizationState == .notDetermined {
            authorizationState = answerToRequest
            notifyObservers()
        }
        return authorizationState
    }

    public func calendars() async throws -> [CalendarInfo] {
        try throwIfFailing()
        return authorizationState == .granted ? storedCalendars : []
    }

    public func events(in interval: DateInterval) async throws -> [Event] {
        try throwIfFailing()
        guard authorizationState == .granted else { return [] }
        return storedEvents.filter { event in
            event.start < interval.end && (event.end > interval.start || event.start >= interval.start)
        }
    }

    public func event(_ ref: EventRef) async throws -> Event? {
        try throwIfFailing()
        guard authorizationState == .granted else { return nil }
        return storedEvents.first { $0.ref == ref }
    }

    /// Like EventKit: `.futureOccurrences` changes are applied to this occurrence only (no recurrence
    /// expansion here), deletions remove this and every later occurrence of the same Event.
    public func save(_ details: EventDetails, to ref: EventRef?, span: RecurrenceSpan) async throws -> Event {
        try throwIfFailing()
        try requireAccess()
        guard let calendar = storedCalendars.first(where: { $0.id == details.calendarID }) else {
            throw InMemoryCalendarError.calendarNotFound
        }
        guard calendar.isWritable else { throw InMemoryCalendarError.calendarReadOnly }
        let saved: Event
        if let ref {
            guard let index = storedEvents.firstIndex(where: { $0.ref == ref }) else {
                throw InMemoryCalendarError.eventNotFound
            }
            saved = Event(ref: ref, details: details, isRecurring: storedEvents[index].isRecurring)
            storedEvents[index] = saved
        } else {
            createdCount += 1
            saved = Event(ref: EventRef(eventID: "event-\(createdCount)"), details: details)
            storedEvents.append(saved)
        }
        notifyObservers()
        return saved
    }

    public func delete(_ ref: EventRef, span: RecurrenceSpan) async throws {
        try throwIfFailing()
        try requireAccess()
        guard let deleted = storedEvents.first(where: { $0.ref == ref }) else {
            throw InMemoryCalendarError.eventNotFound
        }
        guard storedCalendars.first(where: { $0.id == deleted.calendarID })?.isWritable ?? false else {
            throw InMemoryCalendarError.calendarReadOnly
        }
        storedEvents.removeAll { event in
            guard event.ref.eventID == ref.eventID else { return false }
            guard span == .futureOccurrences, let from = ref.occurrenceDate,
                  let date = event.ref.occurrenceDate else { return event.ref == ref }
            return date >= from
        }
        notifyObservers()
    }

    public nonisolated func changes() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        _Concurrency.Task { await self.addObserver(continuation, id: id) }
        continuation.onTermination = { _ in _Concurrency.Task { await self.removeObserver(id: id) } }
        return stream
    }

    // MARK: Test controls

    /// Adds an Event as if another app had created it, and signals a change.
    public func add(_ event: Event) {
        storedEvents.append(event)
        notifyObservers()
    }

    /// Changes the permission as if the user had changed it in the system settings, and signals a change.
    public func setAuthorization(_ authorization: CalendarAuthorization) {
        authorizationState = authorization
        notifyObservers()
    }

    /// Makes the next call that can throw fail with `error`.
    public func failNextCall(with error: any Error) {
        nextError = error
    }

    // MARK: Private

    private func throwIfFailing() throws {
        if let error = nextError {
            nextError = nil
            throw error
        }
    }

    private func requireAccess() throws {
        guard authorizationState == .granted else { throw InMemoryCalendarError.notAuthorized }
    }

    private func addObserver(_ continuation: AsyncStream<Void>.Continuation, id: UUID) {
        observers[id] = continuation
    }

    private func removeObserver(id: UUID) {
        observers[id] = nil
    }

    private func notifyObservers() {
        for continuation in observers.values { continuation.yield() }
    }
}

/// Errors of `InMemoryCalendarStore`, standing in for EventKit's.
public enum InMemoryCalendarError: Error, Hashable, Sendable, LocalizedError {
    case notAuthorized
    case calendarNotFound
    case calendarReadOnly
    case eventNotFound

    public var errorDescription: String? {
        switch self {
        case .notAuthorized: "No access to calendars."
        case .calendarNotFound: "No such calendar."
        case .calendarReadOnly: "The calendar is read-only."
        case .eventNotFound: "No such Event."
        }
    }
}

extension Event {
    init(ref: EventRef, details: EventDetails, isRecurring: Bool = false) {
        self.init(
            ref: ref, calendarID: details.calendarID, title: details.title, start: details.start,
            end: details.end, isAllDay: details.isAllDay, notes: details.notes, isRecurring: isRecurring
        )
    }
}
