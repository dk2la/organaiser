import Foundation
import OrganaiserCore
import Testing

/// The Capture screen's model: typed transcript in, Proposal cards out.
@MainActor
struct CaptureModelTests {
    @Test func submittingTheTranscriptShowsItsProposalsAndClearsTheField() async throws {
        let testbed = CaptureTestbed(llm: FakeCaptureLLM(replies: [[
            .createTask(title: "Buy milk"), .createTask(title: "Call mum")
        ]]))
        let model = CaptureModel(service: testbed.service)
        model.transcript = "Buy milk and call mum"

        await model.submit()

        #expect(model.capture?.proposals.map(\.title) == ["Buy milk", "Call mum"])
        #expect(model.transcript.isEmpty)
        #expect(model.errorMessage == nil)
    }

    @Test func confirmingAndDiscardingUpdateTheCards() async throws {
        let testbed = CaptureTestbed(llm: FakeCaptureLLM(replies: [[
            .createTask(title: "Buy milk"), .createTask(title: "Call mum")
        ]]))
        let model = CaptureModel(service: testbed.service)
        model.transcript = "Buy milk and call mum"
        await model.submit()
        let proposals = try #require(model.capture?.proposals)

        await model.confirm(proposals[0])
        await model.discard(proposals[1])

        #expect(model.capture?.proposals.map(\.state) == [.confirmed, .discarded])
        #expect(model.capture?.createdItems.map(\.label) == ["Task T-1"])
        #expect(try await testbed.taskTitles() == ["Buy milk"])
    }

    @Test func aFailureShowsAMessageKeepsTheTranscriptAndCanBeRetried() async throws {
        let llm = FakeCaptureLLM(replies: [[.createTask(title: "Buy milk")]])
        await llm.failNextCall(with: .missingAPIKey)
        let model = CaptureModel(service: CaptureTestbed(llm: llm).service)
        model.transcript = "Buy milk"

        await model.submit()

        #expect(model.errorMessage
            == "Could not make Proposals: There is no OpenRouter API key. Add yours in Settings > Capture.")
        #expect(model.canRetry)

        await model.retry()

        #expect(model.errorMessage == nil)
        #expect(model.capture?.proposals.map(\.title) == ["Buy milk"])
    }

    @Test func theLatestCaptureIsShownAgainWhenTheScreenOpens() async throws {
        let testbed = CaptureTestbed(llm: FakeCaptureLLM(replies: [[.createTask(title: "Buy milk")]]))
        let made = try await testbed.service.capture(transcript: "Buy milk")
        let model = CaptureModel(service: testbed.service)

        await model.load()

        #expect(model.capture?.id == made.id)
    }
}
