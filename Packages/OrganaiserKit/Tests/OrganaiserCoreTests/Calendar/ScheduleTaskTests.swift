import Foundation
import OrganaiserCore
import Testing

struct ScheduleTaskTests {
    private func events(_ commands: CommandLayer) async throws -> [Event] {
        try await commands.execute(ListEvents(start: day(0), end: day(7)), as: .user)
    }

    @Test func schedulingATaskCreatesAnEventWithItsTitleLinkedBothWays() async throws {
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home, .work]))
        let task = try await commands.execute(CreateTask(title: "Write the report"), as: .user)

        let scheduled = try await commands.execute(
            ScheduleTask(task: "T-1", calendarID: "work", start: day(1, hour: 10), end: day(1, hour: 12)), as: .user
        )

        let event = try #require(try await events(commands).first)
        #expect(event == scheduled.event)
        #expect(event.title == "Write the report")
        #expect(event.calendarID == "work")
        #expect(event.start == day(1, hour: 10))
        #expect(event.end == day(1, hour: 12))
        #expect(event.linkedTaskID == task.id)
        let stored = try await commands.execute(GetTask(task: "T-1"), as: .user).task
        #expect(stored.eventLinks?.map(\.externalID) == [event.externalID])
    }
}
