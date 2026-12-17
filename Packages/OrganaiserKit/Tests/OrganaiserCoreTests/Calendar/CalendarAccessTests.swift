import Foundation
import OrganaiserCore
import Testing

struct CalendarAccessTests {
    @Test(arguments: [CalendarAuthorization.notDetermined, .denied, .restricted])
    func withoutAccessListingEventsIsAnAccessError(authorization: CalendarAuthorization) async {
        let calendar = InMemoryCalendarStore(
            authorization: authorization, calendars: [.home], events: [.sample("Run", calendar: .home, start: day(1))]
        )
        let commands = makeCommandLayer(calendar: calendar)

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(ListEvents(start: day(0), end: day(7)), as: .user)
        }

        #expect(error == .calendarAccess(authorization))
    }

    @Test func withoutAccessListingCalendarsIsAnAccessError() async {
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(authorization: .denied, calendars: [.home]))

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(ListCalendars(), as: .agent(name: "Claude"))
        }

        #expect(error == .calendarAccess(.denied))
    }

    @Test func theAccessErrorTellsTheUserHowToGrantAccess() {
        #expect(CommandError.calendarAccess(.denied).localizedDescription
            == "Organaiser has no access to your calendars. "
            + "Allow it in System Settings > Privacy & Security > Calendars.")
        #expect(CommandError.calendarAccess(.notDetermined).localizedDescription
            == "Organaiser has not been given access to your calendars yet. Allow access to see your Events.")
    }

    @Test func afterTheUserGrantsAccessEventsAreListed() async throws {
        let calendar = InMemoryCalendarStore(
            authorization: .notDetermined, calendars: [.home], events: [.sample("Run", calendar: .home, start: day(1))]
        )
        let commands = makeCommandLayer(calendar: calendar)

        #expect(try await calendar.requestAccess() == .granted)
        let events = try await commands.execute(ListEvents(start: day(0), end: day(7)), as: .user)

        #expect(events.map(\.title) == ["Run"])
    }
}
