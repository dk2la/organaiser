import Foundation
import OrganaiserCore
import Testing

/// Editing a Proposal and changing its type before it is confirmed.
/// The clock is Thursday 17 December 2026, 14:30 in Moscow (`day(3)`).
struct CaptureProposalEditTests {
    private func testbed(_ replies: [[LLMToolCall]]) -> CaptureTestbed {
        CaptureTestbed(
            llm: FakeCaptureLLM(replies: replies),
            commands: makeCommandLayer(
                calendar: InMemoryCalendarStore(calendars: [.home, .work], defaultCalendarID: "work"),
                now: CaptureTestbed.now))
    }

    private func events(_ capture: CaptureTestbed) async throws -> [Event] {
        try await capture.commands.execute(ListEvents(start: day(0), end: day(14)), as: .user)
    }

    // MARK: - Editing

    @Test func anEditedProposalIsAppliedAsEditedAndMarkedEditedAndConfirmed() async throws {
        let capture = testbed([[.createTask(title: "By milk")]])
        _ = try await capture.commands.execute(CreateProject(name: "Home", key: "HOME"), as: .user)
        let made = try await capture.service.capture(transcript: "Buy milk")
        let proposal = made.proposals[0]

        let edited = try await capture.service.edit(
            proposal.id, in: made.id,
            to: .createTask(CreateTask(title: "Buy milk", projectKey: "HOME", plannedDate: Day("2026-12-18"))))
        #expect(edited.proposal(proposal.id)?.state == .pending)
        #expect(edited.proposal(proposal.id)?.title == "Buy milk")
        #expect(edited.proposal(proposal.id)?.isEdited == true)
        #expect(try await capture.taskTitles().isEmpty)

        let confirmed = try await capture.service.confirm(proposal.id, in: made.id)

        let task = try await capture.commands.execute(GetTask(task: "HOME-1"), as: .user).task
        #expect(task.title == "Buy milk")
        #expect(task.plannedDate == Day("2026-12-18"))
        #expect(confirmed.proposal(proposal.id)?.state == .editedAndConfirmed)
        #expect(confirmed.createdItems.map(\.label) == ["Task HOME-1"])
        let entries = try await capture.commands.execute(ListActivityLog(), as: .user)
        #expect(entries.map(\.commandName) == ["create_task", "create_project"])
        #expect(entries.map(\.actor) == [.user, .user])
    }

    @Test func anUneditedProposalIsJustConfirmed() async throws {
        let capture = testbed([[.createTask(title: "Buy milk")]])
        let made = try await capture.service.capture(transcript: "Buy milk")

        let confirmed = try await capture.service.confirm(made.proposals[0].id, in: made.id)

        #expect(confirmed.proposals[0].state == .confirmed)
        #expect(confirmed.proposals[0].isEdited == false)
    }

    @Test func aDecidedProposalCannotBeEdited() async throws {
        let capture = testbed([[.createTask(title: "Buy milk"), .createTask(title: "Call mom")]])
        let made = try await capture.service.capture(transcript: "Buy milk, call mom")
        _ = try await capture.service.confirm(made.proposals[0].id, in: made.id)
        _ = try await capture.service.discard(made.proposals[1].id, in: made.id)

        for (proposal, state) in zip(made.proposals, [ProposalState.confirmed, .discarded]) {
            let error = await #expect(throws: CaptureError.self) {
                try await capture.service.edit(
                    proposal.id, in: made.id, to: .createTask(CreateTask(title: "Something else")))
            }
            #expect(error == .alreadyDecided(state))
        }
        #expect(try await capture.taskTitles() == ["Buy milk"])
    }

    @Test func anInvalidEditFailsOnConfirmAndTheProposalStaysPending() async throws {
        let capture = testbed([[.createTask(title: "Buy milk")]])
        let made = try await capture.service.capture(transcript: "Buy milk")
        let proposal = made.proposals[0]
        _ = try await capture.service.edit(proposal.id, in: made.id, to: .createTask(CreateTask(title: "  ")))

        await #expect(throws: CaptureError.self) {
            try await capture.service.confirm(proposal.id, in: made.id)
        }

        let kept = try #require(try await capture.service.captures().first?.proposal(proposal.id))
        #expect(kept.state == .pending)
        #expect(try await capture.taskTitles().isEmpty)
    }

    @Test func retryingKeepsTheProposalsTheUserEdited() async throws {
        let capture = testbed([
            [.createTask(title: "By milk"), .createTask(title: "Call mom")],
            [.createTask(title: "Walk the dog")]
        ])
        let made = try await capture.service.capture(transcript: "Buy milk, call mom")
        _ = try await capture.service.edit(
            made.proposals[0].id, in: made.id, to: .createTask(CreateTask(title: "Buy milk")))

        let retried = try await capture.service.retry(made.id)

        #expect(retried.proposals.map(\.title) == ["Buy milk", "Walk the dog"])
        #expect(retried.proposals.map(\.state) == [.pending, .pending])
    }

    @Test func aProposalSavedBeforeEditingExistedStillLoads() throws {
        let id = UUID()
        let json = """
            {"id":"\(id.uuidString)","state":"pending","command":{"createTask":{"_0":{"title":"Buy milk"}}}}
            """
        let proposal = try JSONDecoder().decode(Proposal.self, from: Data(json.utf8))

        #expect(proposal.title == "Buy milk")
        #expect(proposal.isEdited == false)
    }

    // MARK: - Changing the type

    @Test func anEventChangedIntoATaskKeepsTitleAndDayAndDropsTheRest() async throws {
        let capture = testbed([[.call("create_event", [
            "title": "Renew passport", "start": "2026-12-18T10:00", "notes": "Bring photos"
        ])]])
        let made = try await capture.service.capture(transcript: "Renew passport tomorrow at 10")
        let proposal = made.proposals[0]

        let changed = try await capture.service.changeType(of: proposal.id, in: made.id, to: .task)

        #expect(changed.proposal(proposal.id)?.command
            == .createTask(CreateTask(title: "Renew passport", plannedDate: Day("2026-12-18"))))
        let confirmed = try await capture.service.confirm(proposal.id, in: made.id)
        let task = try await capture.commands.execute(GetTask(task: "T-1"), as: .user).task
        #expect(task.title == "Renew passport")
        #expect(task.plannedDate == Day("2026-12-18"))
        #expect(try await events(capture).isEmpty)
        #expect(confirmed.proposal(proposal.id)?.state == .editedAndConfirmed)
        #expect(confirmed.createdItems.map(\.label) == ["Task T-1"])
    }

    @Test func aTaskChangedIntoAnEventBecomesAnAllDayEventOnItsDayInTheDefaultCalendar() async throws {
        let capture = testbed([[.call("create_task", [
            "title": "Mom's birthday", "projectKey": "HOME", "deadline": "2026-12-20", "plannedDate": "2026-12-19"
        ])]])
        _ = try await capture.commands.execute(CreateProject(name: "Home", key: "HOME"), as: .user)
        let made = try await capture.service.capture(transcript: "Mom's birthday on Saturday")
        let proposal = made.proposals[0]

        _ = try await capture.service.changeType(of: proposal.id, in: made.id, to: .event)
        let confirmed = try await capture.service.confirm(proposal.id, in: made.id)

        let event = try #require(try await events(capture).first)
        #expect(event.title == "Mom's birthday")
        #expect(event.isAllDay)
        #expect(event.start == day(5))
        #expect(event.end == day(6))
        #expect(event.calendarID == "work")
        #expect(try await capture.taskTitles().isEmpty)
        #expect(confirmed.proposal(proposal.id)?.state == .editedAndConfirmed)
    }

    @Test func aProposalWithoutADayBecomesAnAllDayEventToday() async throws {
        let capture = testbed([[.call("create_note", ["title": "Team lunch", "body": "Book a table"])]])
        let made = try await capture.service.capture(transcript: "Note: team lunch, book a table")

        let changed = try await capture.service.changeType(of: made.proposals[0].id, in: made.id, to: .event)

        #expect(changed.proposals[0].command == .createEvent(CreateEvent(
            calendarID: nil, title: "Team lunch", start: day(3), end: day(4), isAllDay: true, notes: "Book a table")))
    }

    @Test func aTaskAndANoteSwapTitleAndProjectAndDropTheRest() async throws {
        let capture = testbed([[
            .call("create_task", ["title": "Ideas for the trip", "projectKey": "HOME", "deadline": "2026-12-20"]),
            .call("create_note", ["title": "Call the plumber", "body": "About the leak", "projectKey": "HOME"])
        ]])
        _ = try await capture.commands.execute(CreateProject(name: "Home", key: "HOME"), as: .user)
        let made = try await capture.service.capture(transcript: "Ideas for the trip; call the plumber")

        _ = try await capture.service.changeType(of: made.proposals[0].id, in: made.id, to: .note)
        let changed = try await capture.service.changeType(of: made.proposals[1].id, in: made.id, to: .task)

        #expect(changed.proposals.map(\.command) == [
            .createNote(CreateNote(title: "Ideas for the trip", projectKey: "HOME")),
            .createTask(CreateTask(title: "Call the plumber", projectKey: "HOME"))
        ])
    }

    @Test func anEventChangedIntoANoteKeepsItsNotesAsTheText() async throws {
        let capture = testbed([[.call("create_event", [
            "title": "Book club", "start": "2026-12-18T19:00", "notes": "Chapter 3"
        ])]])
        let made = try await capture.service.capture(transcript: "Book club tomorrow at 7, chapter 3")

        let changed = try await capture.service.changeType(of: made.proposals[0].id, in: made.id, to: .note)

        #expect(changed.proposals[0].command == .createNote(CreateNote(title: "Book club", body: "Chapter 3")))
    }

    @Test func aDeadlineAndAPlannedDateSwapKeepingTheTaskAndDay() async throws {
        let capture = testbed([[.call("set_task_deadline", ["task": "T-1", "deadline": "2026-12-21"])]])
        _ = try await capture.commands.execute(CreateTask(title: "Fix sync"), as: .user)
        let made = try await capture.service.capture(transcript: "I'll work on T-1 on Monday")

        let changed = try await capture.service.changeType(of: made.proposals[0].id, in: made.id, to: .plannedDate)
        _ = try await capture.service.confirm(made.proposals[0].id, in: made.id)

        #expect(changed.proposals[0].command
            == .setTaskPlannedDate(SetTaskPlannedDate(task: "T-1", plannedDate: Day("2026-12-21"))))
        let task = try await capture.commands.execute(GetTask(task: "T-1"), as: .user).task
        #expect(task.plannedDate == Day("2026-12-21"))
        #expect(task.deadline == nil)
    }

    @Test func aProjectChangedIntoATaskKeepsItsNameAndDropsTheStarterTasks() async throws {
        let capture = testbed([[.call("create_project", [
            "name": "Kitchen renovation", "key": "KIT", "starterTasks": ["Measure walls"]
        ])]])
        let made = try await capture.service.capture(transcript: "New project kitchen renovation: measure walls")

        let changed = try await capture.service.changeType(of: made.proposals[0].id, in: made.id, to: .task)

        #expect(changed.proposals[0].command == .createTask(CreateTask(title: "Kitchen renovation")))
    }

    @Test func eachTypeOffersOnlyTheTypesItsFieldsCanMake() {
        let task = ProposedCommand.createTask(CreateTask(title: "Buy milk"))
        let note = ProposedCommand.createNote(CreateNote(title: "Ideas"))
        let deadline = ProposedCommand.setTaskDeadline(SetTaskDeadline(task: "T-1", deadline: Day("2026-12-21")))
        let project = ProposedCommand.createProject(CreateProject(name: "Kitchen", key: "KIT"))

        #expect(task.otherTypes == [.event, .note])
        #expect(note.otherTypes == [.task, .event])
        #expect(deadline.otherTypes == [.plannedDate])
        #expect(project.otherTypes == [.task, .event, .note])
    }

    @Test func aTypeTheFieldsCannotMakeIsRefused() async throws {
        let capture = testbed([[.call("create_note", ["title": "Ideas"])]])
        let made = try await capture.service.capture(transcript: "Note: ideas")

        for type in [ProposalType.deadline, .plannedDate, .project] {
            let error = await #expect(throws: CaptureError.self) {
                try await capture.service.changeType(of: made.proposals[0].id, in: made.id, to: type)
            }
            #expect(error == .cannotChangeType(from: .note, into: type))
        }
        #expect(CaptureError.cannotChangeType(from: .note, into: .deadline).localizedDescription
            == "A Note Proposal cannot become a Deadline.")
        #expect(try await capture.service.captures().first?.proposals[0].isEdited == false)
    }

    @Test func changingTheTypeBackToTheProposedOneIsNoEdit() async throws {
        let capture = testbed([[.createTask(title: "Buy milk")]])
        let made = try await capture.service.capture(transcript: "Buy milk")
        let proposal = made.proposals[0]

        _ = try await capture.service.changeType(of: proposal.id, in: made.id, to: .note)
        _ = try await capture.service.changeType(of: proposal.id, in: made.id, to: .task)
        let confirmed = try await capture.service.confirm(proposal.id, in: made.id)

        #expect(confirmed.proposal(proposal.id)?.state == .confirmed)
    }

    // MARK: - Tasks from a Note

    @Test func anEditedTaskFromANoteStillLinksBackToTheNote() async throws {
        let capture = testbed([[.createTask(title: "By seeds")]])
        let note = try await capture.commands.execute(CreateNote(title: "Garden", body: "Buy seeds"), as: .user)
        let batch = try await capture.service.generateTasks(fromNote: note.id)
        let proposal = batch.proposals[0]

        // The editor does not show the link, so an edit may come without it.
        _ = try await capture.service.edit(
            proposal.id, in: batch.id, to: .createTask(CreateTask(title: "Buy seeds", plannedDate: Day("2026-12-19"))))
        let confirmed = try await capture.service.confirm(proposal.id, in: batch.id)

        let task = try await capture.commands.execute(GetTask(task: "T-1"), as: .user)
        #expect(task.task.title == "Buy seeds")
        #expect(task.task.noteID == note.id)
        #expect(confirmed.proposal(proposal.id)?.state == .editedAndConfirmed)
    }

    @Test func aTaskFromANoteCannotChangeType() async throws {
        let capture = testbed([[.createTask(title: "Buy seeds")]])
        let note = try await capture.commands.execute(CreateNote(title: "Garden", body: "Buy seeds"), as: .user)
        let batch = try await capture.service.generateTasks(fromNote: note.id)

        let error = await #expect(throws: CaptureError.self) {
            try await capture.service.changeType(of: batch.proposals[0].id, in: batch.id, to: .event)
        }
        #expect(error == .cannotChangeType(from: .task, into: .event))
        #expect(error?.localizedDescription == "A Task Proposal cannot become an Event.")
        await #expect(throws: CaptureError.self) {
            try await capture.service.edit(
                batch.proposals[0].id, in: batch.id, to: .createNote(CreateNote(title: "Buy seeds")))
        }
        #expect(try await capture.service.taskProposals(forNote: note.id).first?.proposals[0].isEdited == false)
    }
}
