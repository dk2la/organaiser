import Foundation
import OrganaiserCore
import Testing

struct ListEventsTests {
    @Test func listsTheEventsOfAllCalendarsInTheRangeInStartOrder() async throws {
        let calendar = InMemoryCalendarStore(
            calendars: [.home, .work],
            events: [
                .sample("Run", calendar: .home, start: day(2, hour: 7)),
                .sample("Standup", calendar: .work, start: day(1, hour: 10)),
                .sample("Next week", calendar: .work, start: day(9, hour: 10))
            ]
        )
        let commands = makeCommandLayer(calendar: calendar)

        let events = try await commands.execute(ListEvents(start: day(0), end: day(7)), as: .user)

        #expect(events.map(\.title) == ["Standup", "Run"])
        #expect(events.map(\.calendarID) == [CalendarInfo.work.id, CalendarInfo.home.id])
    }

    @Test func anEventThatStartedBeforeTheRangeAndEndsInsideItIsListed() async throws {
        let calendar = InMemoryCalendarStore(
            calendars: [.home],
            events: [
                .sample("Overnight flight", calendar: .home, start: day(-1, hour: 22), hours: 4),
                .sample("Ended before", calendar: .home, start: day(-1, hour: 10)),
                .sample("Trip", calendar: .home, start: day(-2), hours: 24 * 3, isAllDay: true)
            ]
        )
        let commands = makeCommandLayer(calendar: calendar)

        let events = try await commands.execute(ListEvents(start: day(0), end: day(7)), as: .user)

        #expect(events.map(\.title) == ["Trip", "Overnight flight"])
    }

    @Test(arguments: [0, -1]) func aRangeThatDoesNotEndAfterItsStartIsAValidationError(days: Int) async {
        let commands = makeCommandLayer()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(ListEvents(start: day(0), end: day(days)), as: .user)
        }

        #expect(error == .validation(field: "end", message: "The end of the range must be after its start."))
    }

    @Test func aRangeLongerThanFourYearsIsAValidationError() async {
        let commands = makeCommandLayer()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(ListEvents(start: day(0), end: day(5 * 365)), as: .user)
        }

        #expect(error == .validation(field: "end", message: "The range can be at most four years long."))
    }

    @Test func aCalendarErrorIsATypedError() async {
        struct EventKitDown: Error {}
        let calendar = InMemoryCalendarStore(calendars: [.home])
        await calendar.failNextCall(with: EventKitDown())
        let commands = makeCommandLayer(calendar: calendar)

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(ListEvents(start: day(0), end: day(7)), as: .user)
        }

        guard case .calendarFailed = error else {
            Issue.record("Expected a calendar error, got \(String(describing: error))")
            return
        }
    }

    @Test func listingEventsIsNotRecordedInTheActivityLog() async throws {
        let calendar = InMemoryCalendarStore(
            calendars: [.home], events: [.sample("Run", calendar: .home, start: day(1))]
        )
        let commands = makeCommandLayer(calendar: calendar)

        _ = try await commands.execute(ListEvents(start: day(0), end: day(7)), as: .agent(name: "Claude"))

        #expect(try await commands.execute(ListActivityLog(), as: .user).isEmpty)
    }

    @Test func tasksNeverAppearAmongEvents() async throws {
        let calendar = InMemoryCalendarStore(
            calendars: [.home], events: [.sample("Run", calendar: .home, start: day(1))]
        )
        let commands = makeCommandLayer(calendar: calendar, now: day(1, hour: 9))
        _ = try await commands.execute(CreateTask(title: "Write report"), as: .user)

        let events = try await commands.execute(ListEvents(start: day(0), end: day(7)), as: .user)

        #expect(events.map(\.title) == ["Run"])
    }
}
