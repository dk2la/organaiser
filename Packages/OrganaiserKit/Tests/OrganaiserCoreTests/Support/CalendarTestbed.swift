import Foundation
@testable import OrganaiserCore

/// The Calendar over a calendar in memory, on Wednesday 16 December 2026 at 10:20 in Moscow. Its Events, by the day of
/// December: "Review" 14 at 10, "Lunch" 15 at 13, "Call" 15 at 16, "Gym" 17 at 18, "Trip" all day on 18.
@MainActor
final class CalendarTestbed {
    let store: InMemoryCalendarStore
    let clock: FixedWallClock
    let commands: CommandLayer
    let model: CalendarModel
    private(set) var notices: [String] = []

    static let holidays = CalendarInfo(
        id: "holidays", title: "Holidays", color: CalendarColor(red: 0, green: 0, blue: 1), isWritable: false)

    init(
        authorization: CalendarAuthorization = .granted, calendars: [CalendarInfo] = [.home, .work, holidays],
        events: [Event] = CalendarTestbed.events, tracker: InMemoryTrackerStore = InMemoryTrackerStore()
    ) {
        store = InMemoryCalendarStore(
            authorization: authorization, calendars: calendars, defaultCalendarID: "work", events: events,
            timeZone: testTimeZone)
        clock = FixedWallClock(now: day(2, hour: 10).addingTimeInterval(20 * 60))
        commands = CommandLayer(store: tracker, calendar: store, clock: clock)
        model = CalendarModel(commands: commands, calendarStore: store)
        model.onMessage = { [weak self] text, _ in self?.notices.append(text) }
    }

    nonisolated static let events = [
        Event.sample("Review", calendar: .work, start: day(0, hour: 10)),
        .sample("Lunch", calendar: .home, start: day(1, hour: 13), hours: 1.5),
        .sample("Call", calendar: .work, start: day(1, hour: 16)),
        .sample("Gym", calendar: .home, start: day(3, hour: 18)),
        .sample("Trip", calendar: .home, start: day(4), hours: 24, isAllDay: true)
    ]

    /// A daily run at 7:00 from Monday on.
    nonisolated static let run = Event(
        ref: EventRef(eventID: "run", occurrenceDate: day(0, hour: 7)), calendarID: "home", title: "Run",
        start: day(0, hour: 7), end: day(0, hour: 8), isRecurring: true, recurrence: Recurrence(frequency: .daily))

    func event(_ title: String) throws -> Event {
        guard let event = model.events.first(where: { $0.title == title }) else { throw CommandError.notFound(title) }
        return event
    }

    var titles: [String] { model.events.map(\.title) }
    var highlighted: String? { model.highlighted?.title }

    func perform(_ action: AppAction) async -> Bool {
        let done = model.actions.perform(action)
        await model.settle()
        return done
    }

    func open(_ title: String) async throws -> EventPanelModel {
        if model.events.isEmpty { await model.refresh() }
        model.open(try event(title))
        guard let panel = model.panel else { throw CommandError.notFound("The panel") }
        return panel
    }

    /// Every Event of December, read from the calendar itself.
    func stored() async throws -> [Event] {
        try await store.events(in: DateInterval(start: day(-13), end: day(18)))
    }
}
