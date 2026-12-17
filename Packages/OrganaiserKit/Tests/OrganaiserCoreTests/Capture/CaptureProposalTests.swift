import Foundation
import OrganaiserCore
import Testing

struct CaptureProposalTests {
    @Test func oneTranscriptWithSeveralThingsBecomesSeveralTaskProposals() async throws {
        let llm = FakeCaptureLLM(replies: [[
            .createTask(title: "Buy milk"),
            .createTask(title: "Call the dentist"),
            .createTask(title: "Renew the passport")
        ]])
        let capture = CaptureTestbed(llm: llm)

        let result = try await capture.service.capture(
            transcript: "Buy milk, call the dentist and renew the passport")

        #expect(result.transcript == "Buy milk, call the dentist and renew the passport")
        #expect(result.status == .processed)
        #expect(result.proposals.map(\.title) == ["Buy milk", "Call the dentist", "Renew the passport"])
        #expect(result.proposals.allSatisfy { $0.state == .pending && $0.typeName == "Task" })
        // Nothing is created before the user confirms.
        #expect(try await capture.taskTitles().isEmpty)
    }

    @Test func aConfirmedProposalCreatesTheTaskAsTheUserAndTheCaptureRecordsIt() async throws {
        let capture = CaptureTestbed(llm: FakeCaptureLLM(replies: [[
            .createTask(title: "Buy milk"), .createTask(title: "Call the dentist")
        ]]))
        let made = try await capture.service.capture(transcript: "Buy milk and call the dentist")

        let result = try await capture.service.confirm(made.proposals[1].id, in: made.id)

        #expect(try await capture.taskTitles() == ["Call the dentist"])
        let log = try await capture.commands.execute(ListActivityLog(), as: .user)
        #expect(log.map(\.commandName) == ["create_task"])
        #expect(log.map(\.actor) == [.user])
        let board = try await capture.commands.execute(ListBoard(), as: .user)
        let task = try #require(board.columns.flatMap(\.tasks).first)
        #expect(result.createdItems == [.task(id: task.id, key: task.key)])
        #expect(result.proposals.map(\.state) == [.pending, .confirmed])
        #expect(result.createdItems.map(\.label) == ["Task T-1"])
    }

    @Test func aDiscardedProposalCreatesNothing() async throws {
        let capture = CaptureTestbed(llm: FakeCaptureLLM(replies: [[.createTask(title: "Buy milk")]]))
        let made = try await capture.service.capture(transcript: "Buy milk")

        let result = try await capture.service.discard(made.proposals[0].id, in: made.id)

        #expect(result.proposals.map(\.state) == [.discarded])
        #expect(result.createdItems.isEmpty)
        #expect(try await capture.taskTitles().isEmpty)
        #expect(try await capture.commands.execute(ListActivityLog(), as: .user).isEmpty)
    }

    @Test func aDecidedProposalCannotBeConfirmedOrDiscardedAgain() async throws {
        let capture = CaptureTestbed(llm: FakeCaptureLLM(replies: [[
            .createTask(title: "Buy milk"), .createTask(title: "Call the dentist")
        ]]))
        let made = try await capture.service.capture(transcript: "Buy milk and call the dentist")
        _ = try await capture.service.confirm(made.proposals[0].id, in: made.id)
        _ = try await capture.service.discard(made.proposals[1].id, in: made.id)

        await #expect(throws: CaptureError.alreadyDecided(.confirmed)) {
            try await capture.service.confirm(made.proposals[0].id, in: made.id)
        }
        await #expect(throws: CaptureError.alreadyDecided(.discarded)) {
            try await capture.service.confirm(made.proposals[1].id, in: made.id)
        }
        #expect(try await capture.taskTitles() == ["Buy milk"])
    }

    @Test func proposalsAssignOnlyExistingProjects() async throws {
        let llm = FakeCaptureLLM(replies: [[
            .createTask(title: "Fix the sync bug", projectKey: "org"),
            .createTask(title: "Plan the garden", projectKey: "GARDEN")
        ]])
        let capture = CaptureTestbed(llm: llm)
        _ = try await capture.commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)

        let made = try await capture.service.capture(transcript: "Fix the sync bug in Organaiser, plan the garden")

        #expect(made.proposals.map(\.command) == [
            .createTask(CreateTask(title: "Fix the sync bug", projectKey: "ORG")),
            .createTask(CreateTask(title: "Plan the garden"))
        ])
        let confirmed = try await capture.service.confirm(made.proposals[0].id, in: made.id)
        #expect(confirmed.createdItems.map(\.label) == ["Task ORG-1"])
        #expect(try await capture.commands.execute(ListProjects(), as: .user).map(\.key) == ["ORG"])
    }

    @Test func theLLMIsOfferedCreateTaskWithTheExistingProjectKeysTheDateAndTheTimeZone() async throws {
        let llm = FakeCaptureLLM()
        let capture = CaptureTestbed(llm: llm, modelID: "anthropic/claude-haiku-4.5")
        _ = try await capture.commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        _ = try await capture.commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)

        _ = try await capture.service.capture(transcript: "Купить молоко")

        let request = try #require(await llm.requests.first)
        #expect(request.modelID == "anthropic/claude-haiku-4.5")
        #expect(request.transcript == "Купить молоко")
        #expect(request.tools[0].name == "create_task")
        #expect(request.tools[0].parameters == .object([
            ArgumentProperty(name: "title", schema: .string(), isRequired: true, description: "The Task's title."),
            ArgumentProperty(
                name: "projectKey", schema: .oneOf(["ORG", "WORK"]), isRequired: false,
                description: CreateTask.argumentDescriptions["projectKey"]),
            ArgumentProperty(
                name: "deadline", schema: .string(format: "date"), isRequired: false,
                description: CreateTask.argumentDescriptions["deadline"]),
            ArgumentProperty(
                name: "plannedDate", schema: .string(format: "date"), isRequired: false,
                description: CreateTask.argumentDescriptions["plannedDate"])
        ]))
        #expect(request.instructions.contains("Thursday, 17 December 2026, 14:30"))
        #expect(request.instructions.contains("Europe/Moscow (UTC+03:00)"))
        #expect(request.instructions.contains("ORG: Organaiser; WORK: Work"))
    }

    @Test func withoutProjectsNoToolHasAProjectKey() async throws {
        let llm = FakeCaptureLLM()
        let capture = CaptureTestbed(llm: llm)

        _ = try await capture.service.capture(transcript: "Buy milk")

        let request = try #require(await llm.requests.first)
        for tool in request.tools {
            guard case .object(let properties) = tool.parameters else {
                Issue.record("Expected an object schema")
                return
            }
            #expect(!properties.map(\.name).contains("projectKey"))
        }
    }

    @Test func unusableToolCallsAreDropped() async throws {
        let capture = CaptureTestbed(llm: FakeCaptureLLM(replies: [[
            LLMToolCall(name: "delete_status", arguments: #"{"statusID":"x"}"#),
            LLMToolCall(name: "create_task", arguments: "not json"),
            .createTask(title: "   "),
            .createTask(title: "  Buy milk ")
        ]]))

        let made = try await capture.service.capture(transcript: "Buy milk")

        #expect(made.proposals.map(\.title) == ["Buy milk"])
    }

    @Test func anEmptyTranscriptIsRefused() async throws {
        let llm = FakeCaptureLLM()
        let capture = CaptureTestbed(llm: llm)

        await #expect(throws: CaptureError.emptyTranscript) {
            try await capture.service.capture(transcript: "  \n ")
        }
        #expect(await llm.requests.isEmpty)
    }

    @Test func aFailedLLMCallKeepsTheCaptureAndCanBeRetried() async throws {
        let llm = FakeCaptureLLM(replies: [[.createTask(title: "Buy milk")]])
        await llm.failNextCall(with: .http(status: 429, message: nil))
        let capture = CaptureTestbed(llm: llm)

        let error = await #expect(throws: CaptureError.self) {
            try await capture.service.capture(transcript: "Buy milk")
        }
        #expect(error?.localizedDescription.contains("rate limiting") == true)
        let failed = try #require(try await capture.service.captures().first)
        #expect(failed.transcript == "Buy milk")
        guard case .failed = failed.status else {
            Issue.record("Expected a failed Capture, got \(failed.status)")
            return
        }

        let retried = try await capture.service.retry(failed.id)

        #expect(retried.status == .processed)
        #expect(retried.proposals.map(\.title) == ["Buy milk"])
    }

    @Test func capturesAreKeptBetweenLaunches() async throws {
        let store = InMemoryCaptureStore()
        let commands = makeCommandLayer(now: CaptureTestbed.now)
        let first = CaptureTestbed(llm: FakeCaptureLLM(replies: [[.createTask(title: "Buy milk")]]),
                                   commands: commands, store: store)
        let made = try await first.service.capture(transcript: "Buy milk")

        let relaunched = CaptureTestbed(llm: FakeCaptureLLM(), commands: commands, store: store)
        let result = try await relaunched.service.confirm(made.proposals[0].id, in: made.id)

        #expect(result.createdItems.map(\.label) == ["Task T-1"])
        #expect(try await relaunched.service.captures().map(\.id) == [made.id])
    }

    @Test func aFileCaptureStoreReadsBackWhatItSaved() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "captures-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let capture = Capture(
            id: UUID(), transcript: "Buy milk", createdAt: CaptureTestbed.now, status: .failed(reason: "Offline"),
            proposals: [Proposal(id: UUID(), command: .createTask(CreateTask(title: "Buy milk")), state: .confirmed,
                                 createdItem: .task(id: UUID(), key: TaskKey(prefix: "T", number: 1)))])

        try await FileCaptureStore(file: file).save(capture)

        #expect(try await FileCaptureStore(file: file).load() == [capture])
    }
}
