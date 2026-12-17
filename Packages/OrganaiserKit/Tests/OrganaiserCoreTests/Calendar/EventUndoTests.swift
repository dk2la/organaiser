import Foundation
import OrganaiserCore
import Testing

struct EventUndoTests {
    private func events(_ commands: CommandLayer) async throws -> [Event] {
        try await commands.execute(ListEvents(start: day(0), end: day(7)), as: .user)
    }

    private func latestEntry(_ commands: CommandLayer) async throws -> ActivityEntry {
        try #require(try await commands.execute(ListActivityLog(), as: .user).first)
    }

    private func undoLatest(_ commands: CommandLayer) async throws {
        try await commands.execute(UndoChange(entryID: try await latestEntry(commands).id), as: .user)
    }

    @Test func undoingTheCreationOfAnEventDeletesIt() async throws {
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home]))
        _ = try await commands.execute(
            CreateEvent(calendarID: "home", title: "Run", start: day(1, hour: 7), end: day(1, hour: 8)),
            as: .agent(name: "Claude")
        )

        try await undoLatest(commands)

        #expect(try await events(commands).isEmpty)
        let entry = try await latestEntry(commands)
        #expect(entry.commandName == "undo_change")
        #expect(entry.summary == "Undo: removed Event “Run”")
    }

    @Test func undoingAnEditRestoresTheEvent() async throws {
        let run = Event.sample("Run", calendar: .home, start: day(1, hour: 7))
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home, .work], events: [run]))
        _ = try await commands.execute(
            UpdateEvent(event: run.ref, calendarID: "work", title: "Walk", notes: "Slow"), as: .agent(name: nil)
        )

        try await undoLatest(commands)

        #expect(try await events(commands) == [run])
    }

    @Test func undoingAMoveMovesTheEventBack() async throws {
        let run = Event.sample("Run", calendar: .home, start: day(1, hour: 7))
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home], events: [run]))
        _ = try await commands.execute(MoveEvent(event: run.ref, start: day(2, hour: 9)), as: .user)

        try await undoLatest(commands)

        #expect(try await events(commands) == [run])
    }

    @Test func undoingADeletionCreatesTheEventAgain() async throws {
        let run = Event.sample("Run", calendar: .home, start: day(1, hour: 7))
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home], events: [run]))
        try await commands.execute(DeleteEvent(event: run.ref), as: .user)

        try await undoLatest(commands)

        // EventKit gives a re-created Event a new identifier; everything else is as before.
        let restored = try #require(try await events(commands).first)
        #expect(restored.details == run.details)
        #expect(try await latestEntry(commands).summary == "Undo: created Event “Run”")
    }

    @Test func undoingAnUndoRedoesTheChange() async throws {
        let run = Event.sample("Run", calendar: .home, start: day(1, hour: 7))
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home], events: [run]))
        let moved = try await commands.execute(MoveEvent(event: run.ref, start: day(2, hour: 9)), as: .user)
        try await undoLatest(commands)

        try await undoLatest(commands)

        #expect(try await events(commands) == [moved])
    }

    @Test func anEventThatChangedAfterwardsCannotBeUndone() async throws {
        let run = Event.sample("Run", calendar: .home, start: day(1, hour: 7))
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home], events: [run]))
        _ = try await commands.execute(UpdateEvent(event: run.ref, title: "Walk"), as: .user)
        let edit = try await latestEntry(commands)
        let moved = try await commands.execute(MoveEvent(event: run.ref, start: day(2, hour: 9)), as: .user)

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(UndoChange(entryID: edit.id), as: .user)
        }

        #expect(error == .cannotUndo("This change can no longer be undone: the Event was changed afterwards."))
        #expect(try await events(commands) == [moved])
    }

    @Test func anEventChangedInAnotherAppCannotBeUndone() async throws {
        let run = Event.sample("Run", calendar: .home, start: day(1, hour: 7))
        let calendar = InMemoryCalendarStore(calendars: [.home], events: [run])
        let commands = makeCommandLayer(calendar: calendar)
        let created = try await commands.execute(
            CreateEvent(calendarID: "home", title: "Swim", start: day(3, hour: 7), end: day(3, hour: 8)), as: .user
        )
        var changedElsewhere = created.details
        changedElsewhere.title = "Swim far"
        _ = try await calendar.save(changedElsewhere, to: created.ref, span: .thisOccurrence)

        let error = await #expect(throws: CommandError.self) { try await undoLatest(commands) }

        #expect(error == .cannotUndo("This change can no longer be undone: the Event was changed afterwards."))
    }

    @Test func aChangeToFutureOccurrencesOfARecurringEventCannotBeUndone() async throws {
        let occurrence = Event(
            ref: EventRef(eventID: "run", occurrenceDate: day(1, hour: 7)), calendarID: "home", title: "Run",
            start: day(1, hour: 7), end: day(1, hour: 8), isRecurring: true
        )
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home], events: [occurrence]))
        _ = try await commands.execute(
            UpdateEvent(event: occurrence.ref, title: "Long run", span: .futureOccurrences), as: .user
        )

        let error = await #expect(throws: CommandError.self) { try await undoLatest(commands) }

        #expect(error == .cannotUndo(
            "Changes to all future occurrences of a recurring Event cannot be undone. Change the Event instead."
        ))
    }

    @Test func undoingAnEventChangeNeedsCalendarAccess() async throws {
        let calendar = InMemoryCalendarStore(calendars: [.home])
        let commands = makeCommandLayer(calendar: calendar)
        _ = try await commands.execute(
            CreateEvent(calendarID: "home", title: "Run", start: day(1, hour: 7), end: day(1, hour: 8)), as: .user
        )
        await calendar.setAuthorization(.denied)

        let error = await #expect(throws: CommandError.self) { try await undoLatest(commands) }

        #expect(error == .calendarAccess(.denied))
    }

    @Test func aDeletedOccurrenceOfARecurringEventCannotBeRestored() async throws {
        let occurrence = Event(
            ref: EventRef(eventID: "run", occurrenceDate: day(1, hour: 7)), calendarID: "home", title: "Run",
            start: day(1, hour: 7), end: day(1, hour: 8), isRecurring: true
        )
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home], events: [occurrence]))
        try await commands.execute(DeleteEvent(event: occurrence.ref), as: .user)

        let error = await #expect(throws: CommandError.self) { try await undoLatest(commands) }

        #expect(error == .cannotUndo("A deleted occurrence of a recurring Event cannot be restored."))
    }

    @Test func eventChangesSurviveEncodingAndOlderEntriesHaveNone() throws {
        let run = Event.sample("Run", calendar: .home, start: day(1, hour: 7))
        let entry = ActivityEntry(
            id: UUID(), time: day(0), actor: .user, commandName: "delete_event", arguments: "{}", changes: [],
            eventChanges: [EventChange(before: run, after: nil)]
        )
        let data = try JSONEncoder().encode(entry)
        #expect(try JSONDecoder().decode(ActivityEntry.self, from: data) == entry)

        var older = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        older["eventChanges"] = nil
        let olderData = try JSONSerialization.data(withJSONObject: older)
        #expect(try JSONDecoder().decode(ActivityEntry.self, from: olderData).eventChanges.isEmpty)
    }
}
