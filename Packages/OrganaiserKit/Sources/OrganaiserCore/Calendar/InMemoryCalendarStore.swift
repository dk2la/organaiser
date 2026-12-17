import Foundation

/// A calendar store in memory, for tests and previews. Holds Event occurrences as given
/// (it does not expand recurrence rules).
public actor InMemoryCalendarStore: CalendarStore {
    private var authorizationState: CalendarAuthorization
    /// What `requestAccess` answers when access is not determined yet.
    private var answerToRequest: CalendarAuthorization
    private var storedCalendars: [CalendarInfo]
    private var storedEvents: [Event]
    private var nextError: (any Error)?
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
