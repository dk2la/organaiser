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

    @Test func aWeeklyEventCanHappenOnChosenWeekdays() async throws {
        let commands = makeCommandLayer(calendar: calendar())

        _ = try await commands.execute(
            CreateEvent(calendarID: "home", title: "Gym", start: day(0, hour: 19), end: day(0, hour: 20),
                        recurrence: Recurrence(frequency: .weekly, weekdays: [.thursday, .monday])),
            as: .user
        )

        let listed = try await events(commands, days: 14)
        #expect(listed.map(\.start) == [day(0, hour: 19), day(3, hour: 19), day(7, hour: 19), day(10, hour: 19)])
    }

    @Test func aWeeklyEventWithoutWeekdaysRepeatsOnItsStartWeekdayEveryIntervalWeeks() async throws {
        let commands = makeCommandLayer(calendar: calendar())

        _ = try await commands.execute(
            CreateEvent(calendarID: "home", title: "Review", start: day(2, hour: 10), end: day(2, hour: 11),
                        recurrence: Recurrence(frequency: .weekly, interval: 2)),
            as: .user
        )

        let listed = try await events(commands, days: 35)
        #expect(listed.map(\.start) == [day(2, hour: 10), day(16, hour: 10), day(30, hour: 10)])
    }

    @Test func aMonthlyEventRepeatsOnTheSameDayOfTheMonth() async throws {
        let commands = makeCommandLayer(calendar: calendar())

        _ = try await commands.execute(
            CreateEvent(calendarID: "home", title: "Rent", start: day(1, hour: 9), end: day(1, hour: 10),
                        recurrence: Recurrence(frequency: .monthly)),
            as: .user
        )

        // 15 December 2026, then 15 January and 15 February 2027.
        let listed = try await events(commands, days: 70)
        #expect(listed.map(\.start) == [day(1, hour: 9), day(32, hour: 9), day(63, hour: 9)])
    }

    @Test func aRecurrenceEndStopsTheOccurrences() async throws {
        let commands = makeCommandLayer(calendar: calendar())

        _ = try await commands.execute(
            CreateEvent(calendarID: "home", title: "Run", start: day(0, hour: 7), end: day(0, hour: 8),
                        recurrence: Recurrence(frequency: .daily, end: day(3))),
            as: .user
        )

        #expect(try await events(commands).map(\.start) == (0...2).map { day($0, hour: 7) })
    }

    @Test(arguments: [
        (Recurrence(frequency: .daily, interval: 0), "An Event repeats at least every 1 day, week, month or year."),
        (Recurrence(frequency: .weekly, weekdays: []), "Choose at least one weekday for a weekly Event."),
        (Recurrence(frequency: .daily, weekdays: [.monday]), "Only a weekly Event repeats on chosen weekdays."),
        (Recurrence(frequency: .daily, end: day(0)), "A recurring Event must end repeating after it starts.")
    ])
    func anInvalidRecurrenceIsRejected(recurrence: Recurrence, message: String) async throws {
        let commands = makeCommandLayer(calendar: calendar())

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(
                CreateEvent(calendarID: "home", title: "Run", start: day(1, hour: 7), end: day(1, hour: 8),
                            recurrence: recurrence),
                as: .user
            )
        }

        #expect(error == .validation(field: "recurrence", message: message))
        #expect(try await events(commands).isEmpty)
    }

    @Test func createEventArgumentsMayLeaveOutIsAllDayAndTheInterval() throws {
        let json = """
            {"calendarID": "home", "title": "Run", "start": "2026-12-15T07:00:00Z", "end": "2026-12-15T08:00:00Z",
             "recurrence": {"frequency": "weekly", "weekdays": ["monday"]}}
            """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let command = try decoder.decode(CreateEvent.self, from: Data(json.utf8))

        #expect(command.isAllDay == false)
        #expect(command.recurrence == Recurrence(frequency: .weekly, interval: 1, weekdays: [.monday]))
    }

    @Test func theAgentSeesIsAllDayAndTheRecurrenceAsOptionalArguments() throws {
        guard case .object(let properties) = try ArgumentSchema.arguments(of: CreateEvent.self) else {
            Issue.record("create_event arguments must be an object")
            return
        }
        #expect(Weekday.allCases.map(\.rawValue)
            == ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"])
        let byName = Dictionary(uniqueKeysWithValues: properties.map { ($0.name, $0) })

        #expect(byName["isAllDay"]?.isRequired == false)
        #expect(byName["recurrence"]?.isRequired == false)
        #expect(byName["recurrence"]?.schema == .object([
            ArgumentProperty(name: "frequency", schema: .oneOf(["daily", "weekly", "monthly", "yearly"]),
                             isRequired: true, description: nil),
            ArgumentProperty(name: "interval", schema: .integer, isRequired: false, description: nil),
            ArgumentProperty(
                name: "weekdays",
                schema: .array(items: .oneOf(Weekday.allCases.map(\.rawValue))),
                isRequired: false, description: nil
            ),
            ArgumentProperty(name: "end", schema: .string(format: "date-time"), isRequired: false, description: nil)
        ]))
    }
}
