import Foundation
import OrganaiserCore
import Testing

struct TaskEventsTests {
    private func scheduledTask(
        calendar: InMemoryCalendarStore = InMemoryCalendarStore(calendars: [.home])
    ) async throws -> (CommandLayer, ScheduledTask) {
        let commands = makeCommandLayer(calendar: calendar)
        _ = try await commands.execute(CreateTask(title: "Write the report"), as: .user)
        let scheduled = try await commands.execute(
            ScheduleTask(task: "T-1", calendarID: "home", start: day(1, hour: 10), end: day(1, hour: 11)), as: .user
        )
        return (commands, scheduled)
    }

    @Test func theTaskListsItsEventAsItIsNow() async throws {
        let (commands, scheduled) = try await scheduledTask()
        let moved = try await commands.execute(MoveEvent(event: scheduled.event.ref, start: day(2, hour: 9)), as: .user)

        let linked = try await commands.execute(ListTaskEvents(task: "T-1"), as: .user)

        #expect(linked.map(\.event) == [moved])
        #expect(linked.first?.link.title == "Write the report")
        #expect(linked.first?.link.start == day(1, hour: 10))
    }

    @Test func aDeletedEventIsADeadLinkNotAnError() async throws {
        let (commands, scheduled) = try await scheduledTask()
        try await commands.execute(DeleteEvent(event: scheduled.event.ref), as: .user)

        let linked = try await commands.execute(ListTaskEvents(task: "T-1"), as: .user)

        #expect(linked.count == 1)
        #expect(linked.first?.event == nil)
        #expect(linked.first?.link.title == "Write the report")
    }

    @Test func aDeadLinkCanBeRemovedFromTheTask() async throws {
        let (commands, scheduled) = try await scheduledTask()
        try await commands.execute(DeleteEvent(event: scheduled.event.ref), as: .user)

        let task = try await commands.execute(
            RemoveEventLink(task: "T-1", eventID: scheduled.event.ref.eventID), as: .user)

        #expect(task.eventLinks == nil)
        #expect(try await commands.execute(ListTaskEvents(task: "T-1"), as: .user).isEmpty)
        let entry = try await commands.execute(ListActivityLog(), as: .user).first
        #expect(entry?.commandName == "remove_event_link")
    }

    @Test func removingALinkTheTaskDoesNotHaveIsAnError() async throws {
        let (commands, _) = try await scheduledTask()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(RemoveEventLink(task: "T-1", eventID: "no-such-event"), as: .user)
        }
        #expect(error == .notFound("The Event link"))
    }

    @Test func anUnscheduledTaskHasNoEvents() async throws {
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home]))
        _ = try await commands.execute(CreateTask(title: "Write the report"), as: .user)

        #expect(try await commands.execute(ListTaskEvents(task: "T-1"), as: .user).isEmpty)
    }

    @Test func anotherDeviceFindsTheEventByItsExternalIdentifier() async throws {
        let tracker = InMemoryTrackerStore()
        let commands = makeCommandLayer(store: tracker, calendar: InMemoryCalendarStore(calendars: [.home]))
        _ = try await commands.execute(CreateTask(title: "Write the report"), as: .user)
        let scheduled = try await commands.execute(
            ScheduleTask(task: "T-1", calendarID: "home", start: day(1, hour: 10), end: day(1, hour: 11)), as: .user
        )
        // The same Event as the other device's calendar has it: with an identifier local to that device.
        var elsewhere = scheduled.event
        elsewhere.ref = EventRef(eventID: "other-device-id")
        let otherDevice = makeCommandLayer(
            store: tracker, calendar: InMemoryCalendarStore(calendars: [.home], events: [elsewhere])
        )

        let linked = try await otherDevice.execute(ListTaskEvents(task: "T-1"), as: .user)

        #expect(linked.map(\.event) == [elsewhere])
    }

    @Test func withoutCalendarAccessTheEventsCannotBeListed() async throws {
        let store = InMemoryCalendarStore(calendars: [.home])
        let (commands, _) = try await scheduledTask(calendar: store)
        await store.setAuthorization(.denied)

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(ListTaskEvents(task: "T-1"), as: .user)
        }
        #expect(error == .calendarAccess(.denied))
    }
}

struct EventOpensItsTaskTests {
    @Test func theEventLeadsToItsTaskByTheTaskID() async throws {
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home]))
        _ = try await commands.execute(CreateTask(title: "Write the report"), as: .user)
        let scheduled = try await commands.execute(
            ScheduleTask(task: "T-1", calendarID: "home", start: day(1, hour: 10), end: day(1, hour: 11)), as: .user
        )

        let taskID = try #require(scheduled.event.linkedTaskID)

        #expect(try await commands.execute(GetTask(task: taskID.uuidString), as: .user).task.key.description == "T-1")
        #expect(scheduled.event.url?.absoluteString == "organaiser://task/\(taskID.uuidString)")
    }

    @Test func theEventStillLeadsToItsTaskAfterTheTaskKeyChanged() async throws {
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home]))
        _ = try await commands.execute(CreateTask(title: "Write the report"), as: .user)
        let event = try await commands.execute(
            ScheduleTask(task: "T-1", calendarID: "home", start: day(1, hour: 10), end: day(1, hour: 11)), as: .user
        ).event
        _ = try await commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        _ = try await commands.execute(MoveTaskToProject(task: "T-1", projectKey: "WORK"), as: .user)

        let taskID = try #require(event.linkedTaskID)

        let task = try await commands.execute(GetTask(task: taskID.uuidString), as: .user).task
        #expect(task.key.description == "WORK-1")
        #expect(try await commands.execute(ListTaskEvents(task: "WORK-1"), as: .user).map(\.event) == [event])
    }

    @Test func aCalendarThatDropsTheURLStillLeadsToTheTaskThroughTheNotes() async throws {
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home]))
        let task = try await commands.execute(CreateTask(title: "Write the report"), as: .user)
        var event = try await commands.execute(
            ScheduleTask(task: "T-1", calendarID: "home", start: day(1, hour: 10), end: day(1, hour: 11)), as: .user
        ).event

        event.url = nil

        #expect(event.notes?.contains("Task T-1") == true)
        #expect(event.linkedTaskID == task.id)
    }

    @Test func anOrdinaryEventLeadsNowhere() throws {
        let event = Event.sample("Run", calendar: .home, start: day(1, hour: 7))
        let otherLink = try #require(URL(string: "https://example.com/task/\(UUID().uuidString)"))

        #expect(event.linkedTaskID == nil)
        #expect(TaskLink.taskID(in: otherLink) == nil)
    }
}
