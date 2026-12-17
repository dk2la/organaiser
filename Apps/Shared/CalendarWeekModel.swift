import Foundation
import Observation
import OrganaiserCore

/// State of the Calendar's week view. A thin wrapper: Events come from the `list_events` query;
/// only asking for calendar access goes to the calendar store directly (a system prompt, not a command).
@MainActor
@Observable
final class CalendarWeekModel {
    private let commands: CommandLayer
    private let calendarStore: any CalendarStore

    private(set) var week: CalendarWeek
    private(set) var events: [Event] = []
    private(set) var calendarsByID: [String: CalendarInfo] = [:]
    /// Set when the Calendar is empty because access was not granted.
    private(set) var missingAccess: CalendarAuthorization?
    private(set) var errorMessage: String?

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
}
