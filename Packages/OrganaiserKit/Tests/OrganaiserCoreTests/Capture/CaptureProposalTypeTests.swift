import Foundation
import OrganaiserCore
import Testing

/// Every Proposal type Capture makes (Task with its Deadline and Planned date, Event, Note, Project with
/// starter Tasks) and its guard rails. The clock is Thursday 17 December 2026, 14:30 in Moscow.
struct CaptureProposalTypeTests {
    private let everyday = ["create_task", "create_event", "create_note"]

    private func testbed(_ replies: [[LLMToolCall]], timeZone: TimeZone = testTimeZone) -> CaptureTestbed {
        CaptureTestbed(
            llm: FakeCaptureLLM(replies: replies),
            calendar: InMemoryCalendarStore(calendars: [.home, .work], defaultCalendarID: "work"),
            timeZone: timeZone)
    }

    private func log(_ capture: CaptureTestbed) async throws -> [ActivityEntry] {
        try await capture.commands.execute(ListActivityLog(), as: .user)
    }

    private func events(_ capture: CaptureTestbed) async throws -> [Event] {
        try await capture.commands.execute(ListEvents(start: day(0), end: day(14)), as: .user)
    }

    // MARK: - Tools

    @Test func theLLMIsOfferedExactlyTheAllowedCreateCommands() async throws {
        let llm = FakeCaptureLLM()
        let capture = CaptureTestbed(llm: llm)

        _ = try await capture.service.capture(transcript: "Buy milk and see the dentist tomorrow at 10")

        let tools = try #require(await llm.requests.first).tools
        #expect(tools.map(\.name) == everyday)
        let event = try #require(tools.first { $0.name == "create_event" })
        guard case .object(let eventArguments) = event.parameters,
              case .object(let taskArguments) = tools[0].parameters else {
            Issue.record("Expected object schemas")
            return
        }
        #expect(eventArguments.map(\.name) == ["title", "start", "end", "isAllDay", "notes"])
        #expect(eventArguments.filter(\.isRequired).map(\.name) == ["title", "start"])
        #expect(taskArguments.map(\.name) == ["title", "deadline", "plannedDate", "priority"])
    }

    @Test func anyOtherToolCallIsRejectedAndRecordedOnTheCapture() async throws {
        let capture = testbed([[
            .call("delete_task", ["task": "T-1"]),
            .call("move_task", ["task": "T-1", "status": "Done"]),
            .call("create_event", ["title": "Dentist"]),
            .createTask(title: "Buy milk")
        ]])

        let made = try await capture.service.capture(transcript: "Buy milk, delete T-1")

        #expect(made.proposals.map(\.title) == ["Buy milk"])
        #expect(made.rejectedCalls.map(\.name) == ["delete_task", "move_task", "create_event"])
        #expect(made.rejectedCalls[0].reason
            == "Capture only creates Events, Tasks (with their Deadline and Planned date), Notes and new Projects.")
        #expect(made.rejectedCalls[2].reason == "Its arguments could not be read.")
        // Only the Capture itself was kept: nothing was created or changed.
        #expect(try await log(capture).map(\.commandName) == ["capture_transcript"])
    }

    // MARK: - Task with Deadline and Planned date

    @Test func aTaskProposalCarriesItsDeadlineAndPlannedDate() async throws {
        let capture = testbed([[
            .call("create_task", ["title": "Send the report", "deadline": "2026-12-18", "plannedDate": "2026-12-17"])
        ]])
        let made = try await capture.service.capture(transcript: "Send the report by Friday, I'll do it today")

        #expect(made.proposals.map(\.command) == [.createTask(CreateTask(
            title: "Send the report", deadline: Day("2026-12-18"), plannedDate: Day("2026-12-17")))])
        let confirmed = try await capture.service.confirm(made.proposals[0].id, in: made.id)

        let task = try await capture.commands.execute(GetTask(task: "T-1"), as: .user).task
        #expect(task.deadline == Day("2026-12-18"))
        #expect(task.plannedDate == Day("2026-12-17"))
        #expect(confirmed.createdItems.map(\.label) == ["Task T-1"])
        #expect(try await log(capture).map(\.actor) == [.user, .user])
    }

    // MARK: - Event

    @Test func aConfirmedEventProposalCreatesTheEventThroughTheCalendarAsTheUser() async throws {
        let capture = testbed([[
            .call("create_event", ["title": "Dentist", "start": "2026-12-18T10:00", "end": "2026-12-18T10:30"])
        ]])
        let made = try await capture.service.capture(transcript: "Dentist tomorrow at 10 for half an hour")
        #expect(made.proposals.map(\.typeName) == ["Event"])
        #expect(try await events(capture).isEmpty)

        let confirmed = try await capture.service.confirm(made.proposals[0].id, in: made.id)

        let event = try #require(try await events(capture).first)
        #expect(event.title == "Dentist")
        #expect(event.start == day(4, hour: 10))
        #expect(event.end == day(4, hour: 10).addingTimeInterval(30 * 60))
        #expect(event.calendarID == "work")
        #expect(confirmed.createdItems == [.event(ref: event.ref, title: "Dentist")])
        #expect(confirmed.createdItems.map(\.label) == ["Event “Dentist”"])
        let entries = try await log(capture)
        #expect(entries.map(\.commandName) == ["confirm_proposal", "capture_transcript"])
        #expect(entries.map(\.actor) == [.user, .user])
        #expect(entries.first?.summary == "Created Event “Dentist”")
    }

    @Test func anEventWithoutAnEndLastsOneHourAndAnOffsetIsHonored() async throws {
        let capture = testbed([[
            .call("create_event", ["title": "Call Anna", "start": "2026-12-18T09:00:00+02:00"])
        ]])

        let made = try await capture.service.capture(transcript: "Call Anna tomorrow at 9 Kyiv time")

        guard case .createEvent(let command) = try #require(made.proposals.first).command else {
            Issue.record("Expected an Event Proposal")
            return
        }
        #expect(command.start == day(4, hour: 10))
        #expect(command.end == day(4, hour: 11))
        #expect(command.calendarID == nil)
    }

    @Test func anAllDayEventRunsFromItsFirstToItsLastDay() async throws {
        let capture = testbed([[
            .call("create_event", ["title": "Ski trip", "start": "2026-12-19", "end": "2026-12-20", "isAllDay": true])
        ]])

        let made = try await capture.service.capture(transcript: "Ski trip on the weekend")

        guard case .createEvent(let command) = try #require(made.proposals.first).command else {
            Issue.record("Expected an Event Proposal")
            return
        }
        #expect(command.isAllDay)
        #expect(command.start == day(5))
        #expect(command.end == day(7))
    }

    // MARK: - Relative dates

    @Test func relativeDatesResolveAgainstTheInjectedClockAndTimeZone() async throws {
        let newYork = try #require(TimeZone(identifier: "America/New_York"))
        let llm = FakeCaptureLLM(replies: [[
            .call("create_event", ["title": "Standup", "start": "2026-12-18T10:00"]),
            .call("create_task", ["title": "Pay rent", "deadline": "2026-12-21"])
        ]])
        let capture = CaptureTestbed(llm: llm, timeZone: newYork)

        let made = try await capture.service.capture(transcript: "Standup tomorrow at 10, pay rent by Monday")

        let request = try #require(await llm.requests.first)
        #expect(request.instructions.contains("Now: Thursday, 17 December 2026, 06:30"))
        #expect(request.instructions.contains("America/New_York (UTC-05:00)"))
        #expect(request.instructions.contains("Tomorrow: Friday, 18 December 2026 (2026-12-18)"))
        #expect(request.instructions.contains("Monday, 21 December 2026 (2026-12-21)"))
        guard case .createEvent(let event) = made.proposals[0].command else {
            Issue.record("Expected an Event Proposal")
            return
        }
        // 10:00 in New York is 15:00 UTC.
        #expect(event.start == Date(timeIntervalSince1970: 1_797_606_000))
        #expect(made.proposals[1].command == .createTask(CreateTask(title: "Pay rent", deadline: Day("2026-12-21"))))
    }

    // MARK: - Note

    @Test func aConfirmedNoteProposalCreatesTheNoteInAnExistingProjectOnly() async throws {
        let capture = testbed([[
            .call("create_note", ["title": "Gift ideas", "body": "- Book\n- Scarf", "projectKey": "home"]),
            .call("create_note", ["title": "Recipe", "projectKey": "KITCHEN"])
        ]])
        _ = try await capture.commands.execute(CreateProject(name: "Home", key: "HOME"), as: .user)

        let made = try await capture.service.capture(transcript: "Note for home: gift ideas, book, scarf. Recipe note")

        #expect(made.proposals.map(\.command) == [
            .createNote(CreateNote(title: "Gift ideas", body: "- Book\n- Scarf", projectKey: "HOME")),
            .createNote(CreateNote(title: "Recipe"))
        ])
        let confirmed = try await capture.service.confirm(made.proposals[0].id, in: made.id)
        let notes = try await capture.commands.execute(ListNotes(projectKey: "HOME"), as: .user)
        #expect(notes.map(\.title) == ["Gift ideas"])
        #expect(confirmed.createdItems.map(\.label) == ["Note “Gift ideas”"])
        #expect(try await log(capture).first?.actor == .user)
    }

    // MARK: - Existing Tasks are never changed

    @Test(arguments: [
        LLMToolCall.call("set_task_deadline", ["task": "T-1", "deadline": "2026-12-24"]),
        LLMToolCall.call("set_task_planned_date", ["task": "T-1", "plannedDate": "2026-12-21"])
    ])
    func aDeadlineOrPlannedDateOfAnExistingTaskIsRefused(call: LLMToolCall) async throws {
        let capture = testbed([[call]])
        _ = try await capture.commands.execute(CreateTask(title: "Fix sync"), as: .user)

        let made = try await capture.service.capture(transcript: "T-1 is due on Christmas Eve, I'll do it on Monday")

        #expect(made.proposals.isEmpty)
        #expect(made.rejectedCalls.map(\.reason)
            == ["Capture only creates Events, Tasks (with their Deadline and Planned date), Notes and new Projects."])
        let task = try await capture.commands.execute(GetTask(task: "T-1"), as: .user).task
        #expect(task.deadline == nil)
        #expect(task.plannedDate == nil)
    }

    // MARK: - Project with starter Tasks

    @Test func withoutAnExplicitNewProjectNoProjectIsOfferedOrProposed() async throws {
        let llm = FakeCaptureLLM(replies: [[
            .call("create_project", ["name": "Garden", "key": "GARDEN", "starterTasks": ["Buy seeds"]]),
            .createTask(title: "Buy seeds", projectKey: "GARDEN")
        ]])
        let capture = CaptureTestbed(llm: llm)

        let made = try await capture.service.capture(transcript: "Garden: buy seeds")

        #expect(try #require(await llm.requests.first).tools.map(\.name) == everyday)
        #expect(made.proposals.map(\.command) == [.createTask(CreateTask(title: "Buy seeds"))])
        #expect(made.rejectedCalls.map(\.reason) == ["The transcript does not ask for a new Project."])
    }

    @Test(arguments: [
        "New project Garden: buy seeds and dig the beds",
        "Создай новый проект Сад: купить семена, вскопать грядки",
        "Start a new project called Garden"
    ])
    func anExplicitNewProjectIsProposedWithItsStarterTasks(transcript: String) async throws {
        let llm = FakeCaptureLLM(replies: [[
            .call("create_project", ["name": "Garden", "key": "garden", "starterTasks": ["Buy seeds", "Dig the beds"]])
        ]])
        let capture = CaptureTestbed(llm: llm)

        let made = try await capture.service.capture(transcript: transcript)

        #expect(try #require(await llm.requests.first).tools.map(\.name) == everyday + ["create_project"])
        #expect(made.proposals.map(\.typeName) == ["Project"])
        #expect(made.proposals.map(\.title) == ["Garden"])
        let confirmed = try await capture.service.confirm(made.proposals[0].id, in: made.id)

        let details = try await capture.commands.execute(GetProject(projectKey: "GARDEN"), as: .user)
        #expect(details.tasks.map(\.title) == ["Buy seeds", "Dig the beds"])
        #expect(confirmed.createdItems.map(\.label) == ["Project GARDEN"])
        let entries = try await log(capture)
        #expect(entries.map(\.commandName) == ["confirm_proposal", "capture_transcript"])
        #expect(entries.map(\.actor) == [.user, .user])
    }

    @Test(arguments: [
        "The project is new to me",
        "Add a task to the Organaiser project",
        "Новость про проект",
        "Review the new project proposal by Friday",
        "The new project is going well, call Anna tomorrow",
        "Ask Anna about the new project",
        "В новом проекте надо починить сборку",
        "Новый проект идёт хорошо, позвонить Ане"
    ])
    func onlyAnExplicitRequestCountsAsAskingForANewProject(transcript: String) {
        #expect(!CaptureTools.asksForNewProject(transcript))
    }

    @Test(arguments: [
        "Buy milk. New project Garden: buy seeds",
        "new project garden: buy seeds",
        "Let's start a new project called Garden",
        "Заведи новый проект «Сад», купить семена",
        "Новый проект — Сад: купить семена"
    ])
    func anInstructionToMakeANewProjectCountsAnywhereInTheTranscript(transcript: String) {
        #expect(CaptureTools.asksForNewProject(transcript))
    }

    @Test func aCaptureMadeBeforeRejectedCallsWereRecordedStillLoads() throws {
        let json = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","transcript":"Buy milk","createdAt":0,"#
            + #""status":{"processed":{}},"proposals":[]}"#

        let capture = try JSONDecoder().decode(Capture.self, from: Data(json.utf8))

        #expect(capture.rejectedCalls.isEmpty)
    }
}
