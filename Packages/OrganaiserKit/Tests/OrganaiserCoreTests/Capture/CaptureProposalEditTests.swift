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
}
