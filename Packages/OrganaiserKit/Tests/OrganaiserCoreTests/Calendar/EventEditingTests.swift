import Foundation
import OrganaiserCore
import Testing

struct EventEditingTests {
    private func events(_ commands: CommandLayer) async throws -> [Event] {
        try await commands.execute(ListEvents(start: day(0), end: day(7)), as: .user)
    }

    @Test func aCreatedEventIsInTheCalendar() async throws {
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home, .work]))

        let created = try await commands.execute(
            CreateEvent(calendarID: "work", title: "Standup", start: day(1, hour: 10), end: day(1, hour: 11),
                        notes: "Room 4"),
            as: .user
        )

        let listed = try await events(commands)
        #expect(listed == [created])
        #expect(created.title == "Standup")
        #expect(created.calendarID == "work")
        #expect(created.start == day(1, hour: 10))
        #expect(created.end == day(1, hour: 11))
        #expect(created.notes == "Room 4")
        #expect(created.isAllDay == false)
    }

    @Test func creatingAnEventIsRecordedInTheActivityLogWithItsActor() async throws {
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home]))

        let created = try await commands.execute(
            CreateEvent(calendarID: "home", title: "Run", start: day(1, hour: 7), end: day(1, hour: 8)),
            as: .agent(name: "Claude")
        )

        let log = try await commands.execute(ListActivityLog(), as: .user)
        #expect(log.count == 1)
        #expect(log.first?.actor == .agent(name: "Claude"))
        #expect(log.first?.commandName == "create_event")
        #expect(log.first?.eventChanges == [EventChange(before: nil, after: created)])
        #expect(log.first?.summary == "Created Event “Run”")
    }

    @Test func editingAnEventChangesOnlyTheGivenDetails() async throws {
        let run = Event.sample("Run", calendar: .home, start: day(1, hour: 7))
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home, .work], events: [run]))

        let edited = try await commands.execute(
            UpdateEvent(event: run.ref, calendarID: "work", title: "Long run", notes: "Park"),
            as: .user
        )

        #expect(edited.title == "Long run")
        #expect(edited.calendarID == "work")
        #expect(edited.notes == "Park")
        #expect(edited.start == run.start)
        #expect(edited.end == run.end)
        #expect(try await events(commands) == [edited])
        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.eventChanges == [EventChange(before: run, after: edited)])
        #expect(entry.summary == "Changed Event “Long run”")
    }

    @Test func movingAnEventKeepsItsDuration() async throws {
        let run = Event.sample("Run", calendar: .home, start: day(1, hour: 7), hours: 1.5)
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home], events: [run]))

        let moved = try await commands.execute(MoveEvent(event: run.ref, start: day(3, hour: 18)), as: .user)

        #expect(moved.start == day(3, hour: 18))
        #expect(moved.end == day(3, hour: 18).addingTimeInterval(1.5 * 3600))
        #expect(try await events(commands) == [moved])
        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.commandName == "move_event")
        #expect(entry.summary == "Moved Event “Run”")
    }

    @Test func deletingAnEventRemovesItFromTheCalendar() async throws {
        let run = Event.sample("Run", calendar: .home, start: day(1, hour: 7))
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home], events: [run]))

        try await commands.execute(DeleteEvent(event: run.ref), as: .agent(name: "Claude"))

        #expect(try await events(commands).isEmpty)
        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.actor == .agent(name: "Claude"))
        #expect(entry.eventChanges == [EventChange(before: run, after: nil)])
        #expect(entry.summary == "Removed Event “Run”")
    }

    @Test func eventsInAReadOnlyCalendarCannotBeChanged() async throws {
        let birthdays = CalendarInfo(id: "birthdays", title: "Birthdays", color: .gray, isWritable: false)
        let party = Event.sample("Party", calendar: birthdays, start: day(2, hour: 19))
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home, birthdays], events: [party]))

        let attempts: [@Sendable () async throws -> Void] = [
            { _ = try await commands.execute(
                CreateEvent(calendarID: "birthdays", title: "Cake", start: day(1), end: day(2), isAllDay: true),
                as: .user) },
            { _ = try await commands.execute(UpdateEvent(event: party.ref, title: "Big party"), as: .user) },
            { _ = try await commands.execute(MoveEvent(event: party.ref, start: day(3, hour: 19)), as: .user) },
            { try await commands.execute(DeleteEvent(event: party.ref), as: .user) }
        ]
        for attempt in attempts {
            let error = await #expect(throws: CommandError.self) { try await attempt() }
            #expect(error == .calendarReadOnly("Birthdays"))
        }
        #expect(CommandError.calendarReadOnly("Birthdays").localizedDescription
            == "The calendar “Birthdays” is read-only, so its Events cannot be changed.")
        #expect(try await events(commands) == [party])
        #expect(try await commands.execute(ListActivityLog(), as: .user).isEmpty)
    }

    @Test func anEventCannotBeMovedIntoAReadOnlyCalendar() async throws {
        let birthdays = CalendarInfo(id: "birthdays", title: "Birthdays", color: .gray, isWritable: false)
        let run = Event.sample("Run", calendar: .home, start: day(1, hour: 7))
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home, birthdays], events: [run]))

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(UpdateEvent(event: run.ref, calendarID: "birthdays"), as: .user)
        }

        #expect(error == .calendarReadOnly("Birthdays"))
    }

    @Test(arguments: [CalendarAuthorization.notDetermined, .denied, .restricted])
    func withoutAccessEventsCannotBeChanged(authorization: CalendarAuthorization) async {
        let run = Event.sample("Run", calendar: .home, start: day(1, hour: 7))
        let commands = makeCommandLayer(
            calendar: InMemoryCalendarStore(authorization: authorization, calendars: [.home], events: [run])
        )

        let attempts: [@Sendable () async throws -> Void] = [
            { _ = try await commands.execute(
                CreateEvent(calendarID: "home", title: "Run", start: day(1), end: day(1, hour: 1)), as: .user) },
            { _ = try await commands.execute(UpdateEvent(event: run.ref, title: "Walk"), as: .user) },
            { _ = try await commands.execute(MoveEvent(event: run.ref, start: day(2)), as: .user) },
            { try await commands.execute(DeleteEvent(event: run.ref), as: .user) }
        ]
        for attempt in attempts {
            let error = await #expect(throws: CommandError.self) { try await attempt() }
            #expect(error == .calendarAccess(authorization))
        }
    }

    @Test func invalidDetailsAreRejectedBeforeTheCalendarIsTouched() async throws {
        let run = Event.sample("Run", calendar: .home, start: day(1, hour: 7))
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.home], events: [run]))

        let emptyTitle = await #expect(throws: CommandError.self) {
            try await commands.execute(
                CreateEvent(calendarID: "home", title: "  ", start: day(1), end: day(1, hour: 1)), as: .user)
        }
        let endBeforeStart = await #expect(throws: CommandError.self) {
            try await commands.execute(UpdateEvent(event: run.ref, end: day(1, hour: 6)), as: .user)
        }
        let unknownCalendar = await #expect(throws: CommandError.self) {
            try await commands.execute(
                CreateEvent(calendarID: "nope", title: "Run", start: day(1), end: day(1, hour: 1)), as: .user)
        }
        let unknownEvent = await #expect(throws: CommandError.self) {
            try await commands.execute(DeleteEvent(event: EventRef(eventID: "gone")), as: .user)
        }

        #expect(emptyTitle == .validation(field: "title", message: "An Event needs a title."))
        #expect(endBeforeStart == .validation(field: "end", message: "An Event must end after it starts."))
        #expect(unknownCalendar == .notFound("The calendar"))
        #expect(unknownEvent == .notFound("The Event"))
        #expect(try await events(commands) == [run])
    }

    @Test func aCalendarErrorIsReportedAndNothingIsLogged() async throws {
        let calendar = InMemoryCalendarStore(calendars: [.home])
        let commands = makeCommandLayer(calendar: calendar)
        await calendar.failNextCall(with: InMemoryCalendarError.eventNotFound)

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(
                CreateEvent(calendarID: "home", title: "Run", start: day(1), end: day(1, hour: 1)), as: .user)
        }

        #expect(error == .calendarFailed("No such Event."))
        #expect(try await commands.execute(ListActivityLog(), as: .user).isEmpty)
    }

    @Test func withoutACalendarTheEventGoesIntoTheDefaultCalendarForNewEvents() async throws {
        let commands = makeCommandLayer(
            calendar: InMemoryCalendarStore(calendars: [.home, .work], defaultCalendarID: "work"))

        let created = try await commands.execute(
            CreateEvent(calendarID: nil, title: "Standup", start: day(1, hour: 10), end: day(1, hour: 11)),
            as: .user)

        #expect(created.calendarID == "work")
    }

    @Test func withoutADefaultCalendarTheFirstWritableCalendarByTitleIsUsed() async throws {
        let birthdays = CalendarInfo(
            id: "birthdays", title: "Birthdays", color: CalendarInfo.home.color, isWritable: false)
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: [.work, birthdays, .home]))

        let created = try await commands.execute(
            CreateEvent(calendarID: nil, title: "Standup", start: day(1, hour: 10), end: day(1, hour: 11)),
            as: .user)

        #expect(created.calendarID == "home")
    }

    @Test func withoutAWritableCalendarAnEventCannotBeCreated() async throws {
        let commands = makeCommandLayer(calendar: InMemoryCalendarStore(calendars: []))

        await #expect(throws: CommandError.notFound("A calendar you can add Events to")) {
            try await commands.execute(
                CreateEvent(calendarID: nil, title: "Standup", start: day(1, hour: 10), end: day(1, hour: 11)),
                as: .user)
        }
    }
}
