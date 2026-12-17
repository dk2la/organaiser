import Foundation
import OrganaiserCore
import Testing

struct RecurringEventTests {
    private func calendar() -> InMemoryCalendarStore {
        InMemoryCalendarStore(calendars: [.home, .work], timeZone: testTimeZone)
    }

    /// Events from Monday 14 December 2026 for `days` days.
    private func events(_ commands: CommandLayer, days: Int = 7) async throws -> [Event] {
        try await commands.execute(ListEvents(start: day(0), end: day(days)), as: .user)
    }

    @Test func aDailyEventHasAnOccurrenceEveryDay() async throws {
        let commands = makeCommandLayer(calendar: calendar())

        let created = try await commands.execute(
            CreateEvent(calendarID: "home", title: "Run", start: day(1, hour: 7), end: day(1, hour: 8),
                        recurrence: Recurrence(frequency: .daily)),
            as: .user
        )

        let listed = try await events(commands)
        #expect(listed.map(\.start) == (1...6).map { day($0, hour: 7) })
        #expect(listed.allSatisfy { $0.isRecurring && $0.recurrence == Recurrence(frequency: .daily) })
        #expect(listed.allSatisfy { $0.ref.eventID == created.ref.eventID })
        #expect(listed.map(\.ref.occurrenceDate) == listed.map(\.start))
        #expect(created == listed.first)
    }
}
