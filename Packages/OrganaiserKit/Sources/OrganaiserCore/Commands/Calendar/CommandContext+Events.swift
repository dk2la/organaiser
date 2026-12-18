import Foundation

extension CommandContext {
    /// The calendar with `id`, if Events in it may be created, changed and deleted.
    /// Throws `.notFound` for an unknown calendar and `.calendarReadOnly` for a read-only one.
    public func writableCalendar(_ id: String) async throws(CommandError) -> CalendarInfo {
        let calendars: [CalendarInfo]
        do {
            calendars = try await calendar.calendars()
        } catch {
            throw .calendarFailed(error.localizedDescription)
        }
        guard let found = calendars.first(where: { $0.id == id }) else { throw .notFound("The calendar") }
        guard found.isWritable else { throw .calendarReadOnly(found.title) }
        return found
    }

    /// The user's default calendar for new Events, or else the first writable calendar by title.
    public func calendarForNewEvents() async throws(CommandError) -> CalendarInfo {
        let calendars: [CalendarInfo]
        let defaultID: String?
        do {
            calendars = try await calendar.calendars()
            defaultID = try await calendar.defaultCalendarID()
        } catch {
            throw .calendarFailed(error.localizedDescription)
        }
        let writable = calendars.filter(\.isWritable)
        if let found = writable.first(where: { $0.id == defaultID }) { return found }
        let byTitle = writable.sorted {
            ($0.title.localizedLowercase, $0.id) < ($1.title.localizedLowercase, $1.id)
        }
        guard let first = byTitle.first else { throw .notFound("A calendar you can add Events to") }
        return first
    }

    /// The Event occurrence `ref` points to; throws `.notFound` when it no longer exists.
    public func existingEvent(_ ref: EventRef) async throws(CommandError) -> Event {
        let found: Event?
        do {
            found = try await calendar.event(ref)
        } catch {
            throw .calendarFailed(error.localizedDescription)
        }
        guard let found else { throw .notFound("The Event") }
        return found
    }

    /// Creates an Event (`ref` nil) or changes one in the calendar. Commands change Events only through
    /// this method and `deleteEvent`, so the command layer records the change in the Activity log.
    public mutating func saveEvent(
        _ details: EventDetails, to ref: EventRef?, span: RecurrenceSpan = .thisOccurrence
    ) async throws(CommandError) -> Event {
        let before: Event? = if let ref { try await existingEvent(ref) } else { nil }
        let saved: Event
        do {
            saved = try await calendar.save(details, to: ref, span: span)
        } catch {
            throw .calendarFailed(error.localizedDescription)
        }
        eventChanges.append(EventChange(before: before, after: saved, span: span))
        return saved
    }

    /// Deletes an Event occurrence (with `.futureOccurrences`, also the later ones) and records it
    /// for the Activity log, like `saveEvent`.
    public mutating func deleteEvent(
        _ ref: EventRef, span: RecurrenceSpan = .thisOccurrence
    ) async throws(CommandError) {
        let before = try await existingEvent(ref)
        do {
            try await calendar.delete(ref, span: span)
        } catch {
            throw .calendarFailed(error.localizedDescription)
        }
        eventChanges.append(EventChange(before: before, after: nil, span: span))
    }
}
