import Foundation
import OrganaiserCore
import Testing

struct ListCalendarsTests {
    @Test func listsAllCalendarsWithTheirColorsSortedByTitle() async throws {
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.work, .home]))

        let calendars = try await commands.execute(ListCalendars(), as: .user)

        #expect(calendars.map(\.title) == ["Home", "Work"])
        #expect(calendars.first?.color == CalendarColor(red: 0.2, green: 0.6, blue: 1))
    }
}
