import Foundation
import OrganaiserCore
import Testing

/// Captures recorded without a network: the audio waits on the device, is transcribed later
/// (fake STT), deleted right after, and the transcript goes through the usual Proposal flow (fake LLM).
struct CaptureQueueTests {
    private let audio = Data(repeating: 7, count: 3 * 3_200 + 100)

    @Test func queuedAudioIsTranscribedDeletedAndProcessedWhenTheNetworkReturns() async throws {
        let testbed = CaptureTestbed(
            llm: FakeCaptureLLM(replies: [[.createTask(title: "Buy milk")]]),
            transcriber: .offline)

        let queued = try await testbed.service.queue(audio: audio)

        #expect(queued.status == .queued)
        #expect(queued.transcript.isEmpty)
        #expect(await testbed.audio.audio(for: queued.id) == audio)

        // Still offline: the Capture stays queued with its audio.
        #expect(await testbed.service.processQueue().isEmpty)
        #expect(try await testbed.service.captures().map(\.status) == [.queued])
        #expect(await testbed.audio.audio(for: queued.id) == audio)

        testbed.transcriber.use(.hearing("Buy milk"))
        let processed = await testbed.service.processQueue()

        #expect(processed.map(\.id) == [queued.id])
        let capture = try #require(try await testbed.service.captures().first)
        #expect(capture.transcript == "Buy milk")
        #expect(capture.status == .processed)
        #expect(capture.proposals.map(\.title) == ["Buy milk"])
        #expect(await testbed.audio.audio(for: queued.id) == nil)
        #expect(await testbed.llm.requests.map(\.transcript) == ["Buy milk"])
    }
}
