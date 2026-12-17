import Foundation

/// A calendar store in memory, for tests and previews. Non-recurring Events (and hand-made occurrences)
/// are held as given. A recurring Event (one with a `recurrence`) is held as a series and expanded into
/// occurrences when read, with EventKit's semantics: a change to one occurrence detaches it, a change to
/// it and all future ones splits the series (the later part becomes a new Event), and a change to how
/// the Event repeats always applies to all future occurrences. New Events get the identifiers
/// `event-1`, `event-2`, … and the external identifiers `external-1`, `external-2`, …
public actor InMemoryCalendarStore: CalendarStore {
    private var authorizationState: CalendarAuthorization
    /// What `requestAccess` answers when access is not determined yet.
    private var answerToRequest: CalendarAuthorization
    private var storedCalendars: [CalendarInfo]
    private let storedDefaultCalendarID: String?
    private var storedEvents: [Event]
    private var series: [Series] = []
    /// Days, weeks and months of recurring Events are counted in this calendar.
    private let calendar: Calendar
    private var nextError: (any Error)?
    private var createdCount = 0
    private var observers: [UUID: AsyncStream<Void>.Continuation] = [:]

    public init(
        authorization: CalendarAuthorization = .granted,
        answerToRequest: CalendarAuthorization = .granted,
        calendars: [CalendarInfo] = [],
        defaultCalendarID: String? = nil,
        events: [Event] = [],
        timeZone: TimeZone = .current
    ) {
        authorizationState = authorization
        self.answerToRequest = answerToRequest
        storedCalendars = calendars
        storedDefaultCalendarID = defaultCalendarID
        storedEvents = events.filter { $0.recurrence == nil }
        series = events.filter { $0.recurrence != nil }.map(Series.init(event:))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        self.calendar = calendar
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
        let seriesOccurrences = series.flatMap { occurrences(of: $0, before: interval.end) }
        return (storedEvents + seriesOccurrences).filter { event in
            event.start < interval.end && (event.end > interval.start || event.start >= interval.start)
        }
    }

    public func event(_ ref: EventRef) async throws -> Event? {
        try throwIfFailing()
        guard authorizationState == .granted else { return nil }
        return find(ref)
    }

    public func event(externalID: String) async throws -> Event? {
        try throwIfFailing()
        guard authorizationState == .granted else { return nil }
        if let found = storedEvents.first(where: { $0.externalID == externalID }) { return found }
        return series.first { $0.externalID == externalID }.map { $0.occurrence(at: $0.details.start) }
    }

    public func save(_ details: EventDetails, to ref: EventRef?, span: RecurrenceSpan) async throws -> Event {
        try throwIfFailing()
        try requireAccess()
        guard let calendar = storedCalendars.first(where: { $0.id == details.calendarID }) else {
            throw InMemoryCalendarError.calendarNotFound
        }
        guard calendar.isWritable else { throw InMemoryCalendarError.calendarReadOnly }
        let saved: Event
        if let ref {
            guard find(ref) != nil else { throw InMemoryCalendarError.eventNotFound }
            if let index = series.firstIndex(where: { $0.eventID == ref.eventID }),
               let date = ref.occurrenceDate {
                saved = saveOccurrence(details, at: date, ofSeriesAt: index, span: span)
            } else if let index = storedEvents.firstIndex(where: { $0.ref == ref }) {
                let stored = storedEvents[index]
                if details.recurrence != nil && !stored.isRecurring {
                    // A one-off Event that starts repeating keeps its identifier.
                    storedEvents.remove(at: index)
                    saved = startSeries(eventID: ref.eventID, externalID: stored.externalID, details: details)
                } else {
                    saved = Event(
                        ref: ref, details: details, isRecurring: stored.isRecurring, externalID: stored.externalID
                    )
                    storedEvents[index] = saved
                }
            } else {
                throw InMemoryCalendarError.eventNotFound
            }
        } else {
            saved = insert(details)
        }
        notifyObservers()
        return saved
    }

    public func delete(_ ref: EventRef, span: RecurrenceSpan) async throws {
        try throwIfFailing()
        try requireAccess()
        guard let deleted = find(ref) else { throw InMemoryCalendarError.eventNotFound }
        guard storedCalendars.first(where: { $0.id == deleted.calendarID })?.isWritable ?? false else {
            throw InMemoryCalendarError.calendarReadOnly
        }
        if let index = series.firstIndex(where: { $0.eventID == ref.eventID }), let date = ref.occurrenceDate {
            if span == .thisOccurrence {
                series[index].changed[date] = nil
                series[index].deleted.insert(date)
            } else {
                endSeries(at: index, before: date)
            }
        } else {
            storedEvents.removeAll { event in
                guard event.ref.eventID == ref.eventID else { return false }
                guard span == .futureOccurrences, let from = ref.occurrenceDate,
                      let date = event.ref.occurrenceDate else { return event.ref == ref }
                return date >= from
            }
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

    /// Adds an Event as if another app had created it, and signals a change. An Event with a
    /// `recurrence` is added as a series whose first occurrence is the Event.
    public func add(_ event: Event) {
        insert(event)
        notifyObservers()
    }

    // MARK: Private

    /// A recurring Event: its first occurrence's details plus the occurrences changed or deleted alone.
    private struct Series {
        var eventID: String
        var externalID: String?
        /// The details of the first occurrence; `recurrence` is never nil.
        var details: EventDetails
        /// Detached occurrences by their original start.
        var changed: [Date: Event] = [:]
        /// Original starts of deleted occurrences.
        var deleted: Set<Date> = []

        init(eventID: String, externalID: String?, details: EventDetails) {
            self.eventID = eventID
            self.externalID = externalID
            self.details = details
        }

        init(event: Event) {
            self.init(eventID: event.ref.eventID, externalID: event.externalID, details: event.details)
        }

        func occurrence(at date: Date) -> Event {
            if let changed = changed[date] { return changed }
            var occurrence = details
            occurrence.start = date
            occurrence.end = date.addingTimeInterval(details.end.timeIntervalSince(details.start))
            return Event(
                ref: EventRef(eventID: eventID, occurrenceDate: date), details: occurrence, isRecurring: true,
                externalID: externalID
            )
        }
    }

    private func insert(_ event: Event) {
        if event.recurrence != nil {
            series.append(Series(event: event))
        } else {
            storedEvents.append(event)
        }
    }

    /// Creates an Event (a series when it repeats) with a new identifier.
    private func insert(_ details: EventDetails) -> Event {
        createdCount += 1
        let eventID = "event-\(createdCount)"
        let externalID = "external-\(createdCount)"
        if details.recurrence != nil { return startSeries(eventID: eventID, externalID: externalID, details: details) }
        let event = Event(ref: EventRef(eventID: eventID), details: details, externalID: externalID)
        storedEvents.append(event)
        return event
    }

    private func startSeries(eventID: String, externalID: String?, details: EventDetails) -> Event {
        let new = Series(eventID: eventID, externalID: externalID, details: details)
        series.append(new)
        return new.occurrence(at: details.start)
    }

    private func occurrences(of series: Series, before limit: Date) -> [Event] {
        starts(of: series, before: limit)
            .filter { !series.deleted.contains($0) }
            .map { series.occurrence(at: $0) }
    }

    private func starts(of series: Series, before limit: Date) -> [Date] {
        series.details.recurrence?.occurrenceStarts(from: series.details.start, before: limit, in: calendar) ?? []
    }

    private func find(_ ref: EventRef) -> Event? {
        if let found = storedEvents.first(where: { $0.ref == ref }) { return found }
        guard let series = series.first(where: { $0.eventID == ref.eventID }), let date = ref.occurrenceDate,
              !series.deleted.contains(date),
              starts(of: series, before: date.addingTimeInterval(1)).last == date else { return nil }
        return series.occurrence(at: date)
    }

    private func saveOccurrence(
        _ details: EventDetails, at date: Date, ofSeriesAt index: Int, span: RecurrenceSpan
    ) -> Event {
        let existing = series[index]
        if span == .thisOccurrence && details.recurrence == existing.details.recurrence {
            let detached = Event(
                ref: EventRef(eventID: existing.eventID, occurrenceDate: date), details: details, isRecurring: true,
                externalID: existing.externalID
            )
            series[index].changed[date] = detached
            return detached
        }
        guard date == existing.details.start else {
            endSeries(at: index, before: date)
            return insert(details)
        }
        // This and all future occurrences of the whole series.
        series.remove(at: index)
        guard details.recurrence != nil else {
            let event = Event(
                ref: EventRef(eventID: existing.eventID), details: details, externalID: existing.externalID
            )
            storedEvents.append(event)
            return event
        }
        return startSeries(eventID: existing.eventID, externalID: existing.externalID, details: details)
    }

    /// Ends the series before the occurrence at `date`, like EventKit's `.futureEvents` on a later occurrence;
    /// removes it when `date` is its first occurrence.
    private func endSeries(at index: Int, before date: Date) {
        guard date > series[index].details.start else {
            series.remove(at: index)
            return
        }
        series[index].details.recurrence?.end = date.addingTimeInterval(-1)
        series[index].changed = series[index].changed.filter { $0.key < date }
        series[index].deleted = series[index].deleted.filter { $0 < date }
    }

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
extension InMemoryCalendarStore {
    /// Changes the permission as if the user had changed it in the system settings, and signals a change.
    public func setAuthorization(_ authorization: CalendarAuthorization) {
        authorizationState = authorization
        notifyObservers()
    }

    /// Makes the next call that can throw fail with `error`.
    public func failNextCall(with error: any Error) {
        nextError = error
    }

    public func defaultCalendarID() async throws -> String? {
        try throwIfFailing()
        return authorizationState == .granted ? storedDefaultCalendarID : nil
    }
}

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
    init(ref: EventRef, details: EventDetails, isRecurring: Bool = false, externalID: String? = nil) {
        self.init(
            ref: ref, calendarID: details.calendarID, title: details.title, start: details.start,
            end: details.end, isAllDay: details.isAllDay, notes: details.notes, isRecurring: isRecurring,
            recurrence: details.recurrence, url: details.url, externalID: externalID
        )
    }
}
