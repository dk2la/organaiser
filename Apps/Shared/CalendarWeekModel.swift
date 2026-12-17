import Foundation
import Observation
import OrganaiserCore

/// State of the Calendar's week view. A thin wrapper: Events come from the `list_events` query;
/// only asking for calendar access goes to the calendar store directly (a system prompt, not a command).
@MainActor
@Observable
final class CalendarWeekModel {
    let commands: CommandLayer
    private let calendarStore: any CalendarStore

    private(set) var week: CalendarWeek
    private(set) var events: [Event] = []
    private(set) var calendarsByID: [String: CalendarInfo] = [:]
    /// Set when the Calendar is empty because access was not granted.
    private(set) var missingAccess: CalendarAuthorization?
    private(set) var errorMessage: String?
    /// The Event being created or edited in the Event editor, if it is open.
    var editing: EventForm?
    /// A dropped occurrence of a recurring Event, waiting for the user to choose which occurrences move.
    var pendingMove: PendingMove?

    init(commands: CommandLayer, calendarStore: any CalendarStore, now: Date = Date()) {
        self.commands = commands
        self.calendarStore = calendarStore
        week = CalendarWeek(containing: now, timeZone: .current, firstWeekday: Calendar.current.firstWeekday)
    }

    var days: [(day: CalendarDay, schedule: DaySchedule)] {
        week.days.map { ($0, $0.schedule(of: events)) }
    }

    func color(of event: Event) -> CalendarColor {
        calendarsByID[event.calendarID]?.color ?? .gray
    }

    func refresh() async {
        do {
            let calendars = try await commands.execute(ListCalendars(), as: .user)
            let range = week.interval
            let events = try await commands.execute(ListEvents(start: range.start, end: range.end), as: .user)
            calendarsByID = Dictionary(calendars.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            self.events = events
            missingAccess = nil
            errorMessage = nil
        } catch .calendarAccess(let authorization) {
            events = []
            missingAccess = authorization
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Refreshes whenever the calendars change, also from other apps. Runs until the view goes away.
    func followChanges() async {
        for await _ in calendarStore.changes() {
            await refresh()
        }
    }

    /// Shows the system prompt. Returns false when the user has already answered it, so the
    /// view should open the system settings instead.
    func requestAccess() async -> Bool {
        guard missingAccess == .notDetermined else { return false }
        do {
            _ = try await calendarStore.requestAccess()
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
        return true
    }

    func showPreviousWeek() async {
        week = week.previous
        await refresh()
    }

    func showNextWeek() async {
        week = week.next
        await refresh()
    }

    func showThisWeek() async {
        week = CalendarWeek(containing: Date(), timeZone: week.timeZone, firstWeekday: week.firstWeekday)
        await refresh()
    }

    /// Opens the Event editor for a new Event on `day` (in the first writable calendar).
    func newEvent(on day: Date) {
        guard let calendar = calendarsByID.values.writableByTitle.first else { return }
        editing = EventForm(newAt: newEventStart(on: day), calendarID: calendar.id)
    }

    /// Opens the Event editor for a new Event today, or on the first shown day when today is not shown.
    func newEventOnShownDay() {
        let today = Date()
        newEvent(on: week.interval.contains(today) ? today : week.start)
    }

    /// Opens the Event editor for a new Event starting exactly at `start`.
    func newEvent(at start: Date) {
        guard let calendar = calendarsByID.values.writableByTitle.first else { return }
        editing = EventForm(newAt: start, calendarID: calendar.id)
    }

    /// Opens the Event editor for an existing Event.
    func edit(_ event: Event) {
        editing = EventForm(editing: event)
    }

    /// True when there is a calendar new Events can go into.
    var canCreateEvents: Bool { !calendarsByID.values.writableByTitle.isEmpty }

    /// Moves an Event to a new start, keeping its duration (drag and drop in the week grid). For an
    /// occurrence of a recurring Event it first asks whether to move this occurrence or all future ones.
    func move(_ event: Event, to start: Date) async {
        guard event.start != start else { return }
        if event.isRecurring {
            pendingMove = PendingMove(event: event, start: start)
        } else {
            await move(event, to: start, span: .thisOccurrence)
        }
    }

    /// Moves the occurrences `span` names, after the user chose them for a pending move.
    func move(_ event: Event, to start: Date, span: RecurrenceSpan) async {
        pendingMove = nil
        do {
            _ = try await commands.execute(MoveEvent(event: event.ref, start: start, span: span), as: .user)
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// An occurrence of a recurring Event dropped at a new start, before the user chose the occurrences.
struct PendingMove: Identifiable {
    let event: Event
    let start: Date

    var id: EventRef { event.ref }
}

extension Collection<CalendarInfo> {
    /// The calendars new Events can go into, by title.
    var writableByTitle: [CalendarInfo] {
        filter(\.isWritable).sorted { $0.title.localizedLowercase < $1.title.localizedLowercase }
    }
}
