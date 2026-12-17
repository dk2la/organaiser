import Foundation
import Observation
import OrganaiserCore

/// State of the Calendar's month view. Like the week view, Events come from the `list_events` query
/// for the whole month grid; only asking for calendar access goes to the calendar store directly.
@MainActor
@Observable
final class CalendarMonthModel {
    let commands: CommandLayer
    private let calendarStore: any CalendarStore

    private(set) var month: CalendarMonth
    private(set) var events: [Event] = []
    private(set) var calendarsByID: [String: CalendarInfo] = [:]
    /// Set when the Calendar is empty because access was not granted.
    private(set) var missingAccess: CalendarAuthorization?
    private(set) var errorMessage: String?
    /// The Event being created or edited in the Event editor, if it is open.
    var editing: EventForm?

    init(commands: CommandLayer, calendarStore: any CalendarStore, now: Date = Date()) {
        self.commands = commands
        self.calendarStore = calendarStore
        month = CalendarMonth(containing: now, timeZone: .current, firstWeekday: Calendar.current.firstWeekday)
    }

    /// The grid rows; each day with its Events, all-day first.
    var weeks: [[(day: CalendarDay, events: [Event])]] {
        month.weeks.map { week in week.map { ($0, $0.events(of: events)) } }
    }

    func color(of event: Event) -> CalendarColor {
        calendarsByID[event.calendarID]?.color ?? .gray
    }

    func refresh() async {
        do {
            let calendars = try await commands.execute(ListCalendars(), as: .user)
            let range = month.interval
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

    /// Shows the system prompt when the user has not answered it yet.
    func requestAccess() async {
        guard missingAccess == .notDetermined else { return }
        do {
            _ = try await calendarStore.requestAccess()
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
    }

    func showPreviousMonth() async {
        month = month.previous
        await refresh()
    }

    func showNextMonth() async {
        month = month.next
        await refresh()
    }

    func showThisMonth() async {
        month = CalendarMonth(containing: Date(), timeZone: month.timeZone, firstWeekday: month.firstWeekday)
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
        newEvent(on: today >= month.start && today < month.end ? today : month.start)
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
}
