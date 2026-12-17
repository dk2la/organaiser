import Foundation
import OrganaiserCore
import Testing

struct ScheduleTaskTrashTests {
    @Test func aTaskInTrashCannotBeScheduledOrListItsEvents() async throws {
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home]))
        _ = try await commands.execute(CreateTask(title: "Write the report"), as: .user)
        let scheduled = try await commands.execute(
            ScheduleTask(task: "T-1", calendarID: "home", start: day(1, hour: 10), end: day(1, hour: 11)), as: .user
        )
        _ = try await commands.execute(DeleteTask(task: "T-1"), as: .user)
        let inTrash = CommandError.inTrash("Task T-1 “Write the report”")

        await #expect(throws: inTrash) {
            try await commands.execute(
                ScheduleTask(task: "T-1", calendarID: "home", start: day(2, hour: 10), end: day(2, hour: 11)),
                as: .user
            )
        }
        await #expect(throws: inTrash) {
            try await commands.execute(ListTaskEvents(task: "T-1"), as: .user)
        }
        // The Event stays in the calendar: Events are independent of their Task.
        let events = try await commands.execute(ListEvents(start: day(0), end: day(7)), as: .user)
        #expect(events.map(\.ref) == [scheduled.event.ref])
    }

    @Test func aRestoredTaskKeepsItsEventLinks() async throws {
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home]))
        let task = try await commands.execute(CreateTask(title: "Write the report"), as: .user)
        let scheduled = try await commands.execute(
            ScheduleTask(task: "T-1", calendarID: "home", start: day(1, hour: 10), end: day(1, hour: 11)), as: .user
        )
        _ = try await commands.execute(DeleteTask(task: "T-1"), as: .user)

        _ = try await commands.execute(RestoreFromTrash(item: task.id), as: .user)

        let linked = try await commands.execute(ListTaskEvents(task: "T-1"), as: .user)
        #expect(linked.map(\.event) == [scheduled.event])
    }
}
