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
}
