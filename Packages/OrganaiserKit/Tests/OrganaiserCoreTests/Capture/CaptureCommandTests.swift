import Foundation
import OrganaiserCore
import Testing

/// Capture through the command layer (ADR 0002): every step is a command, so the Agent can do it over MCP
/// and every change is in the Activity log with its Actor and can be undone.
struct CaptureCommandTests {
    @Test func theCaptureStepsAreCommandsInTheCatalog() {
        let names = Set(CommandCatalog.all.map { $0.name })

        #expect(names.isSuperset(of: [
            "list_captures", "capture_transcript", "confirm_proposal", "discard_proposal", "retry_capture",
            "change_proposal_type", "generate_tasks_from_note"
        ]))
    }

    @Test func confirmingAProposalIsOneLoggedChangeThatCanBeUndone() async throws {
        let testbed = CaptureTestbed(llm: FakeCaptureLLM(replies: [[.createTask(title: "Buy milk")]]))
        let made = try await testbed.service.capture(transcript: "Buy milk")

        _ = try await testbed.service.confirm(made.proposals[0].id, in: made.id)

        let entry = try #require(try await testbed.commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.commandName == "confirm_proposal")
        #expect(entry.actor == .user)
        #expect(entry.summary == "Created Task T-1 “Buy milk”")

        _ = try await testbed.commands.execute(UndoChange(entryID: entry.id), as: .user)

        #expect(try await testbed.taskTitles().isEmpty)
        #expect(try await testbed.service.captures().first?.proposals.map(\.state) == [.pending])
    }

    @Test func makingACaptureIsLoggedAsTheUsers() async throws {
        let testbed = CaptureTestbed(llm: FakeCaptureLLM(replies: [[.createTask(title: "Buy milk")]]))

        _ = try await testbed.service.capture(transcript: "Buy milk")

        let log = try await testbed.commands.execute(ListActivityLog(), as: .user)
        #expect(log.map(\.commandName) == ["capture_transcript"])
        #expect(log.map(\.summary) == ["Created Capture “Buy milk”"])
    }

    @Test func theAgentListsCapturesAndDecidesProposals() async throws {
        let testbed = CaptureTestbed(llm: FakeCaptureLLM(replies: [[
            .createTask(title: "Buy milk"), .createTask(title: "Call mum")
        ]]))
        let agent = Actor.agent(name: "Claude")
        let made = try await testbed.commands.execute(CaptureTranscript(transcript: "Buy milk, call mum"), as: agent)

        let listed = try await testbed.commands.execute(ListCaptures(), as: agent)
        _ = try await testbed.commands.execute(
            ConfirmProposal(capture: made.id, proposal: made.proposals[0].id), as: agent)
        let decided = try await testbed.commands.execute(
            DiscardProposal(capture: made.id, proposal: made.proposals[1].id), as: agent)

        #expect(listed.map(\.id) == [made.id])
        #expect(decided.proposals.map(\.state) == [.confirmed, .discarded])
        #expect(try await testbed.taskTitles() == ["Buy milk"])
        let log = try await testbed.commands.execute(ListActivityLog(actor: .agent), as: .user)
        #expect(log.map(\.commandName) == ["discard_proposal", "confirm_proposal", "capture_transcript"])
        #expect(log.first?.summary == "Discarded a Proposal of Capture “Buy milk, call mum”")
    }

    @Test func aProposalNeedsAnExistingCapture() async throws {
        let testbed = CaptureTestbed(llm: FakeCaptureLLM())

        let error = await #expect(throws: CommandError.self) {
            try await testbed.commands.execute(ConfirmProposal(capture: UUID(), proposal: UUID()), as: .user)
        }
        #expect(error?.localizedDescription == "The Capture was not found.")
    }

    @Test func aSlowLLMCallDoesNotHoldUpOtherCommands() async throws {
        let llm = WaitingCaptureLLM()
        let commands = CommandLayer(
            store: InMemoryTrackerStore(), clock: FixedWallClock(now: CaptureTestbed.now),
            capture: CapturePipeline(llm: llm, preferences: InMemoryCapturePreferencesStore()))
        let service = CaptureService(commands: commands)

        let capturing = _Concurrency.Task { try await service.capture(transcript: "Buy milk") }
        await llm.waitUntilCalled()
        // The LLM has not answered yet: the user goes on working.
        let meanwhile = try await commands.execute(CreateTask(title: "Meanwhile"), as: .user)
        await llm.answer([.createTask(title: "Buy milk")])
        let made = try await capturing.value

        #expect(made.proposals.map(\.title) == ["Buy milk"])
        #expect(meanwhile.key.description == "T-1")
    }
}

/// An LLM that answers only when the test says so.
private actor WaitingCaptureLLM: CaptureLLM {
    private var reply: CheckedContinuation<[LLMToolCall], Never>?
    private var called: [CheckedContinuation<Void, Never>] = []

    func propose(_ request: ProposalRequest) async throws -> [LLMToolCall] {
        await withCheckedContinuation { continuation in
            reply = continuation
            for waiter in called { waiter.resume() }
            called = []
        }
    }

    func waitUntilCalled() async {
        guard reply == nil else { return }
        await withCheckedContinuation { called.append($0) }
    }

    func answer(_ calls: [LLMToolCall]) {
        reply?.resume(returning: calls)
        reply = nil
    }
}
