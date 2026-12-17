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

    @Test func movingOrEditingTheEventLeavesTheTaskAsItWas() async throws {
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home]))
        _ = try await commands.execute(CreateTask(title: "Write the report"), as: .user)
        let scheduled = try await commands.execute(
            ScheduleTask(task: "T-1", calendarID: "home", start: day(1, hour: 10), end: day(1, hour: 11)), as: .user
        )

        _ = try await commands.execute(MoveEvent(event: scheduled.event.ref, start: day(2, hour: 9)), as: .user)
        let edited = try await commands.execute(
            UpdateEvent(event: scheduled.event.ref, title: "Report, part 1", notes: "Bring coffee"), as: .user
        )

        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).task == scheduled.task)
        // The link back lives in the Event's URL, which editing keeps.
        #expect(edited.linkedTaskID == scheduled.task.id)
    }

    @Test func editingTheTaskLeavesTheEventAsItWas() async throws {
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home]))
        _ = try await commands.execute(CreateTask(title: "Write the report"), as: .user)
        let scheduled = try await commands.execute(
            ScheduleTask(task: "T-1", calendarID: "home", start: day(1, hour: 10), end: day(1, hour: 11)), as: .user
        )

        _ = try await commands.execute(EditTask(task: "T-1", title: "Write the annual report"), as: .user)

        #expect(try await events(commands) == [scheduled.event])
    }

    @Test func aTaskCanBeScheduledMoreThanOnce() async throws {
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home]))
        _ = try await commands.execute(CreateTask(title: "Write the report"), as: .user)
        let first = try await commands.execute(
            ScheduleTask(task: "T-1", calendarID: "home", start: day(1, hour: 10), end: day(1, hour: 11)), as: .user
        )
        let second = try await commands.execute(
            ScheduleTask(task: "t-1", calendarID: "home", start: day(3, hour: 10), end: day(3, hour: 11)), as: .user
        )

        let links = try await commands.execute(GetTask(task: "T-1"), as: .user).task.eventLinks
        #expect(links?.map(\.externalID) == [first.event.externalID, second.event.externalID])
    }
}

struct ScheduleTaskRulesTests {
    private let task = CreateTask(title: "Write the report")

    private func schedule(
        on store: InMemoryCalendarStore, calendarID: String = "home", task: String = "T-1",
        start: Date = day(1, hour: 10), end: Date = day(1, hour: 11)
    ) async throws(CommandError) -> CommandLayer {
        let commands = makeCommandLayer(calendar: store)
        _ = try? await commands.execute(self.task, as: .user)
        _ = try await commands.execute(
            ScheduleTask(task: task, calendarID: calendarID, start: start, end: end), as: .user
        )
        return commands
    }

    @Test func anUnknownTaskIsNotFound() async throws {
        let error = await #expect(throws: CommandError.self) {
            try await schedule(on: InMemoryCalendarStore(calendars: [.home]), task: "T-9")
        }
        #expect(error == .notFound("The Task “T-9”"))
    }

    @Test func theEventMustEndAfterItStarts() async throws {
        let error = await #expect(throws: CommandError.self) {
            try await schedule(on: InMemoryCalendarStore(calendars: [.home]), end: day(1, hour: 9))
        }
        #expect(error == .validation(field: "end", message: "An Event must end after it starts."))
    }

    @Test func withoutCalendarAccessNothingIsScheduled() async throws {
        let error = await #expect(throws: CommandError.self) {
            try await schedule(on: InMemoryCalendarStore(authorization: .denied, calendars: [.home]))
        }
        #expect(error == .calendarAccess(.denied))
    }

    @Test func aReadOnlyCalendarIsRefusedAndTheTaskStaysUnscheduled() async throws {
        let birthdays = CalendarInfo(id: "birthdays", title: "Birthdays", color: .gray, isWritable: false)
        let store = InMemoryCalendarStore(calendars: [.home, birthdays])
        let commands = makeCommandLayer(calendar: store)
        _ = try await commands.execute(task, as: .user)

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(
                ScheduleTask(task: "T-1", calendarID: "birthdays", start: day(1, hour: 10), end: day(1, hour: 11)),
                as: .user
            )
        }

        #expect(error == .calendarReadOnly("Birthdays"))
        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).task.eventLinks == nil)
        #expect(try await commands.execute(ListActivityLog(), as: .user).count == 1)
    }
}

struct ScheduleTaskActivityTests {
    private func latestEntry(_ commands: CommandLayer) async throws -> ActivityEntry {
        try #require(try await commands.execute(ListActivityLog(), as: .user).first)
    }

    private func scheduledTask() async throws -> (CommandLayer, ScheduledTask) {
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home]))
        _ = try await commands.execute(CreateTask(title: "Write the report"), as: .user)
        let scheduled = try await commands.execute(
            ScheduleTask(task: "T-1", calendarID: "home", start: day(1, hour: 10), end: day(1, hour: 11)),
            as: .agent(name: "Claude")
        )
        return (commands, scheduled)
    }

    @Test func schedulingWritesOneEntryWithItsActor() async throws {
        let (commands, _) = try await scheduledTask()

        let entry = try await latestEntry(commands)
        #expect(entry.commandName == "schedule_task")
        #expect(entry.actor == .agent(name: "Claude"))
        #expect(entry.summary == "Scheduled Task T-1 “Write the report”")
    }

    @Test func undoingASchedulingDeletesTheEventAndTheLink() async throws {
        let (commands, _) = try await scheduledTask()

        try await commands.execute(UndoChange(entryID: try await latestEntry(commands).id), as: .user)

        #expect(try await commands.execute(ListEvents(start: day(0), end: day(7)), as: .user).isEmpty)
        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).task.eventLinks == nil)
        #expect(try await latestEntry(commands).summary == "Undo: unscheduled Task T-1 “Write the report”")
    }

    @Test func aSchedulingWhoseEventMovedSinceCannotBeUndone() async throws {
        let (commands, scheduled) = try await scheduledTask()
        let scheduling = try await latestEntry(commands)
        _ = try await commands.execute(MoveEvent(event: scheduled.event.ref, start: day(2, hour: 9)), as: .user)

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(UndoChange(entryID: scheduling.id), as: .user)
        }

        #expect(error == .cannotUndo("This change can no longer be undone: the Event was changed afterwards."))
        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).task == scheduled.task)
    }
}
