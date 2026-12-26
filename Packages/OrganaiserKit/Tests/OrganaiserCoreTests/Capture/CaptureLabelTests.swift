import Foundation
import OrganaiserCore
import Testing

/// Capture fills in the priority and existing labels of new Tasks, and never invents labels.
struct CaptureLabelTests {
    private func testbed(_ calls: LLMToolCall...) async throws -> CaptureTestbed {
        let testbed = CaptureTestbed(llm: FakeCaptureLLM(replies: [calls]))
        _ = try await testbed.commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await testbed.commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        for name in ["Bug", "Idea"] { try await testbed.commands.label(name) }
        try await testbed.commands.label("Design", in: "ORG")
        return testbed
    }

    private func proposed(_ testbed: CaptureTestbed) async throws -> (capture: Capture, tasks: [CreateTask]) {
        let made = try await testbed.service.capture(transcript: "Fix the bug")
        return (made, made.proposals.compactMap {
            if case .createTask(let command) = $0.command { command } else { nil }
        })
    }

    @Test func theLLMIsOfferedTheExistingLabelsAndToldWhoseTheyAre() async throws {
        let testbed = try await testbed()

        _ = try await testbed.service.capture(transcript: "Fix the bug")

        let request = try #require(await testbed.llm.requests.first)
        guard case .object(let arguments) = request.tools[0].parameters else {
            Issue.record("Expected an object schema")
            return
        }
        #expect(arguments.map(\.name) == ["title", "projectKey", "deadline", "plannedDate", "priority", "labels"])
        #expect(arguments.last?.schema == .array(items: .oneOf(["Bug", "Design", "Idea"])))
        #expect(request.instructions.contains("for every Task: Bug, Idea; only with projectKey ORG: Design."))
        #expect(request.instructions.contains("Never invent labels."))
        #expect(!request.tools.contains { $0.name == "create_label" })
    }

    @Test func aConfirmedTaskHasThePriorityAndTheLabels() async throws {
        let testbed = try await testbed(.call("create_task", [
            "title": "Fix the bug", "projectKey": "ORG", "priority": "urgent", "labels": ["bug", "Design"]
        ]))
        let (capture, tasks) = try await proposed(testbed)
        #expect(tasks.map(\.priority) == [.urgent])

        _ = try await testbed.service.confirm(capture.proposals[0].id, in: capture.id)

        #expect(try await testbed.commands.execute(GetTask(task: "ORG-1"), as: .user).task.priority == .urgent)
        #expect(try await testbed.commands.labels(of: "ORG-1") == ["Bug", "Design"])
    }

    @Test func labelsThatDoNotExistOrDoNotFitAreLeftOut() async throws {
        let testbed = try await testbed(
            .call("create_task", ["title": "One", "labels": ["Chore", "Bug"]]),
            .call("create_task", ["title": "Two", "projectKey": "WORK", "labels": ["Design"]]),
            .call("create_task", ["title": "Three", "labels": "Bug", "priority": "whenever"]),
            .call("create_label", ["name": "Chore"]))

        let (capture, tasks) = try await proposed(testbed)

        #expect(tasks.map(\.title) == ["One", "Two", "Three"])
        #expect(tasks.map { $0.labels?.count } == [1, nil, nil])
        #expect(tasks[2].priority == nil)
        #expect(capture.rejectedCalls.map(\.name) == ["create_label"])
        #expect(try await testbed.commands.labelNames() == ["Bug", "ORG Design", "Idea"])
    }

    @Test func aProposalIsConfirmedWithTheLabelsItsTaskCanHaveByThen() async throws {
        let testbed = try await testbed(.call("create_task", [
            "title": "Fix the bug", "projectKey": "ORG", "labels": ["Bug", "Idea", "Design"]
        ]))
        let (capture, tasks) = try await proposed(testbed)
        try await testbed.commands.execute(DeleteLabel(label: "Bug"), as: .user)
        _ = try await testbed.commands.execute(EditLabel(label: "Idea", name: "Thought"), as: .user)
        var moved = tasks[0]
        moved.projectKey = "WORK"
        _ = try await testbed.commands.execute(
            EditProposal(capture: capture.id, proposal: capture.proposals[0].id, command: .createTask(moved)),
            as: .user)

        _ = try await testbed.service.confirm(capture.proposals[0].id, in: capture.id)

        #expect(try await testbed.commands.labels(of: "WORK-1") == ["Thought"])
    }

    @Test func tasksFromANoteGetTheLabelsOfItsProject() async throws {
        let testbed = try await testbed(.call("create_task", ["title": "Sketch", "labels": ["Design"]]))
        let note = try await testbed.commands.execute(
            CreateNote(title: "Look", body: "Sketch it", projectKey: "ORG"), as: .user)

        let batch = try await testbed.service.findTasksAndEvents(inNote: note.id)
        _ = try await testbed.service.confirm(batch.proposals[0].id, in: batch.id)

        #expect(try await testbed.commands.labels(of: "ORG-1") == ["Design"])
        #expect(await testbed.llm.requests.first?.instructions.contains("Never invent labels.") == true)
    }
}
