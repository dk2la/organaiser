import Foundation
import OrganaiserCore
import Testing

/// Changing, moving and deleting occurrences of a recurring Event: "this occurrence" or "all future".
struct RecurringEventChangeTests {
    /// A daily run at 7:00 from Monday 14 December 2026 to Sunday 20 December.
    private let run = Event(
        ref: EventRef(eventID: "run", occurrenceDate: day(0, hour: 7)), calendarID: "home", title: "Run",
        start: day(0, hour: 7), end: day(0, hour: 8), isRecurring: true, recurrence: Recurrence(frequency: .daily)
    )

    private func makeCommands() -> CommandLayer {
        makeCommandLayer(
            calendar: InMemoryCalendarStore(calendars: [.home, .work], events: [run], timeZone: testTimeZone)
        )
    }

    private func events(_ commands: CommandLayer) async throws -> [Event] {
        try await commands.execute(ListEvents(start: day(0), end: day(7)), as: .user)
    }

    private func occurrence(_ offset: Int, of commands: CommandLayer) async throws -> Event {
        try #require(try await events(commands).first { $0.ref.occurrenceDate == day(offset, hour: 7) })
    }

    private func latestEntry(_ commands: CommandLayer) async throws -> ActivityEntry {
        try #require(try await commands.execute(ListActivityLog(), as: .user).first)
    }

    @Test func changingThisOccurrenceLeavesTheOthersAsTheyWere() async throws {
        let commands = makeCommands()
        let wednesday = try await occurrence(2, of: commands)

        let changed = try await commands.execute(
            UpdateEvent(event: wednesday.ref, title: "Long run", span: .thisOccurrence), as: .user
        )

        #expect(changed.ref == wednesday.ref)
        #expect(try await events(commands).map(\.title) == ["Run", "Run", "Long run", "Run", "Run", "Run", "Run"])
        let entry = try await latestEntry(commands)
        #expect(entry.eventChanges == [EventChange(before: wednesday, after: changed, span: .thisOccurrence)])
        #expect(entry.summary == "Changed Event “Long run” (this occurrence)")
    }

    @Test func changingAllFutureOccurrencesKeepsTheEarlierOnes() async throws {
        let commands = makeCommands()
        let wednesday = try await occurrence(2, of: commands)

        let changed = try await commands.execute(
            UpdateEvent(event: wednesday.ref, title: "Long run", span: .futureOccurrences), as: .user
        )

        let listed = try await events(commands)
        #expect(listed.map(\.title) == ["Run", "Run", "Long run", "Long run", "Long run", "Long run", "Long run"])
        #expect(listed.map(\.start) == (0...6).map { day($0, hour: 7) })
        #expect(changed.start == day(2, hour: 7))
        #expect(changed.isRecurring)
        let entry = try await latestEntry(commands)
        #expect(entry.eventChanges.map(\.span) == [.futureOccurrences])
        #expect(entry.summary == "Changed Event “Long run” (this and future occurrences)")
    }

    @Test func movingThisOccurrenceMovesOnlyIt() async throws {
        let commands = makeCommands()
        let tuesday = try await occurrence(1, of: commands)

        _ = try await commands.execute(
            MoveEvent(event: tuesday.ref, start: day(1, hour: 18), span: .thisOccurrence), as: .user
        )

        #expect(try await events(commands).map(\.start)
            == [day(0, hour: 7), day(1, hour: 18)] + (2...6).map { day($0, hour: 7) })
        #expect(try await latestEntry(commands).summary == "Moved Event “Run” (this occurrence)")
    }

    @Test func movingAllFutureOccurrencesMovesTheLaterOnesToo() async throws {
        let commands = makeCommands()
        let thursday = try await occurrence(3, of: commands)

        _ = try await commands.execute(
            MoveEvent(event: thursday.ref, start: day(3, hour: 6), span: .futureOccurrences), as: .user
        )

        let starts = try await events(commands).map(\.start).sorted()
        #expect(starts == [0, 1, 2].map { day($0, hour: 7) } + [3, 4, 5, 6].map { day($0, hour: 6) })
    }

    @Test func deletingThisOccurrenceKeepsTheOthers() async throws {
        let commands = makeCommands()
        let friday = try await occurrence(4, of: commands)

        try await commands.execute(DeleteEvent(event: friday.ref, span: .thisOccurrence), as: .user)

        #expect(try await events(commands).map(\.start) == [0, 1, 2, 3, 5, 6].map { day($0, hour: 7) })
        let entry = try await latestEntry(commands)
        #expect(entry.eventChanges == [EventChange(before: friday, after: nil, span: .thisOccurrence)])
        #expect(entry.summary == "Removed Event “Run” (this occurrence)")
    }

    @Test func deletingAllFutureOccurrencesEndsTheEvent() async throws {
        let commands = makeCommands()
        let friday = try await occurrence(4, of: commands)

        try await commands.execute(DeleteEvent(event: friday.ref, span: .futureOccurrences), as: .user)

        #expect(try await events(commands).map(\.start) == (0...3).map { day($0, hour: 7) })
        #expect(try await latestEntry(commands).summary == "Removed Event “Run” (this and future occurrences)")
    }

    @Test func deletingAllFutureOccurrencesFromTheFirstDeletesTheWholeEvent() async throws {
        let commands = makeCommands()

        try await commands.execute(DeleteEvent(event: run.ref, span: .futureOccurrences), as: .user)

        #expect(try await events(commands).isEmpty)
    }

    @Test func changingHowAnEventRepeatsAppliesToAllFutureOccurrences() async throws {
        let commands = makeCommands()
        let wednesday = try await occurrence(2, of: commands)

        _ = try await commands.execute(
            UpdateEvent(
                event: wednesday.ref, recurrence: Recurrence(frequency: .weekly, weekdays: [.wednesday, .friday])
            ),
            as: .user
        )

        #expect(try await events(commands).map(\.start) == [0, 1, 2, 4].map { day($0, hour: 7) })
        #expect(try await latestEntry(commands).eventChanges.map(\.span) == [.futureOccurrences])
    }

    @Test func anEventCanStopRepeatingFromAnOccurrenceOn() async throws {
        let commands = makeCommands()
        let wednesday = try await occurrence(2, of: commands)

        let changed = try await commands.execute(UpdateEvent(event: wednesday.ref, repeats: false), as: .user)

        #expect(changed.isRecurring == false)
        #expect(changed.recurrence == nil)
        #expect(try await events(commands).map(\.start) == (0...2).map { day($0, hour: 7) })
    }

    @Test func aOneOffEventCanStartRepeating() async throws {
        let walk = Event.sample("Walk", calendar: .home, start: day(5, hour: 10))
        let commands = makeCommandLayer(
            calendar: InMemoryCalendarStore(calendars: [.home], events: [walk], timeZone: testTimeZone)
        )

        let changed = try await commands.execute(
            UpdateEvent(event: walk.ref, recurrence: Recurrence(frequency: .daily)), as: .user
        )

        #expect(changed.isRecurring)
        #expect(try await events(commands).map(\.start) == [day(5, hour: 10), day(6, hour: 10)])
        #expect(try await latestEntry(commands).summary == "Changed Event “Walk”")
    }

    @Test func repeatsTrueNeedsARecurrence() async throws {
        let commands = makeCommands()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(UpdateEvent(event: run.ref, repeats: true), as: .user)
        }

        #expect(error == .validation(
            field: "repeats", message: "To make an Event repeat, pass a recurrence instead of repeats."
        ))
    }

    // MARK: Undo

    private func undoLatest(_ commands: CommandLayer) async throws {
        try await commands.execute(UndoChange(entryID: try await latestEntry(commands).id), as: .user)
    }

    @Test func undoingTheCreationOfARecurringEventDeletesAllItsOccurrences() async throws {
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home], timeZone: testTimeZone))
        _ = try await commands.execute(
            CreateEvent(calendarID: "home", title: "Swim", start: day(1, hour: 7), end: day(1, hour: 8),
                        recurrence: Recurrence(frequency: .daily)),
            as: .user
        )

        try await undoLatest(commands)

        #expect(try await events(commands).isEmpty)
    }

    @Test func undoingAChangeToThisOccurrenceRestoresIt() async throws {
        let commands = makeCommands()
        let before = try await events(commands)
        let wednesday = try await occurrence(2, of: commands)
        _ = try await commands.execute(MoveEvent(event: wednesday.ref, start: day(2, hour: 20)), as: .user)

        try await undoLatest(commands)

        #expect(try await events(commands) == before)
        #expect(try await latestEntry(commands).summary == "Undo: moved Event “Run” (this occurrence)")
    }

    @Test func undoingMakingAOneOffEventRepeatMakesItOneOffAgain() async throws {
        let walk = Event.sample("Walk", calendar: .home, start: day(5, hour: 10))
        let commands = makeCommandLayer(
            calendar: InMemoryCalendarStore(calendars: [.home], events: [walk], timeZone: testTimeZone)
        )
        _ = try await commands.execute(
            UpdateEvent(event: walk.ref, recurrence: Recurrence(frequency: .daily)), as: .user
        )

        try await undoLatest(commands)

        #expect(try await events(commands) == [walk])
    }
}
