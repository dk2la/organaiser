import Foundation
import OrganaiserCore
import Testing

/// The Capture screen's list of Captures and recording without a network.
@MainActor
struct CaptureHistoryModelTests {
    private let chunk = Data(repeating: 3, count: 3_200)

    @Test func recordingWithoutANetworkQueuesTheWholeRecording() async throws {
        let testbed = CaptureTestbed(llm: FakeCaptureLLM(replies: []))
        let recorder = FakeAudioRecorder()
        let model = CaptureModel(
            service: testbed.service, recorder: recorder, transcriber: FakeSpeechTranscriber.offline)

        await model.startRecording()
        await recorder.send(chunk)
        try await eventually { model.isRecordingOffline }
        // The user keeps speaking: nothing said after the network failed is lost.
        #expect(model.isRecording)
        await recorder.send(chunk)
        await recorder.send(chunk)
        await model.stopRecording()

        let capture = try #require(model.capture)
        #expect(capture.status == .queued)
        #expect(await testbed.audio.audio(for: capture.id)?.count == 3 * chunk.count)
        #expect(model.noticeMessage == CaptureModel.queuedMessage)
        #expect(model.errorMessage == nil)
        #expect(model.captures.map(\.id) == [capture.id])
        #expect(!model.isRecording)
        #expect(await testbed.llm.requests.isEmpty)
    }

    @Test func theListShowsEveryCaptureNewestFirstAndOneCanBeOpened() async throws {
        let testbed = CaptureTestbed(llm: FakeCaptureLLM(replies: [
            [.createTask(title: "Buy milk")], [.createTask(title: "Call mum")]
        ]))
        let first = try await testbed.service.capture(transcript: "Buy milk")
        testbed.clock.advance(by: 60)
        let queued = try await testbed.service.queue(audio: chunk)
        let model = CaptureModel(service: testbed.service)

        await model.load()

        #expect(model.captures.map(\.status) == [.queued, .processed])
        #expect(model.captures.map(\.transcript) == ["", "Buy milk"])
        #expect(model.capture?.id == queued.id)

        model.select(first)

        #expect(model.capture?.id == first.id)
        #expect(model.capture?.proposals.map(\.title) == ["Buy milk"])
    }

    @Test func aQueuedCaptureCanBeTranscribedNowAndTheListFollows() async throws {
        let testbed = CaptureTestbed(
            llm: FakeCaptureLLM(replies: [[.createTask(title: "Buy milk")]]), transcriber: .hearing("Buy milk"))
        _ = try await testbed.service.queue(audio: chunk)
        let model = CaptureModel(service: testbed.service)
        await model.load()
        #expect(model.canRetry)

        await model.retry()

        #expect(model.capture?.status == .processed)
        #expect(model.captures.map(\.status) == [.processed])
        #expect(model.capture?.proposals.map(\.title) == ["Buy milk"])
    }

    @Test func aTranscriptionFailureShowsItsReasonAndARetry() async throws {
        let testbed = CaptureTestbed(llm: FakeCaptureLLM(replies: []), transcriber: FakeSpeechTranscriber(
            failure: .service(kind: "quota_exceeded", message: nil)))
        _ = try await testbed.service.queue(audio: chunk)
        let model = CaptureModel(service: testbed.service)
        await model.load()

        await model.retry()

        #expect(model.errorMessage
            == "Could not transcribe the Capture: The ElevenLabs quota is used up. Check your ElevenLabs plan.")
        #expect(model.capture?.status.failureReason == "The ElevenLabs quota is used up. Check your ElevenLabs plan.")
        #expect(model.canRetry)
    }

    @Test func capturesProcessedInTheBackgroundShowUpOnTheScreen() async throws {
        let testbed = CaptureTestbed(
            llm: FakeCaptureLLM(replies: [[.createTask(title: "Buy milk")]]), transcriber: .hearing("Buy milk"))
        let queued = try await testbed.service.queue(audio: chunk)
        let model = CaptureModel(service: testbed.service)
        await model.load()
        let observing = _Concurrency.Task { await model.observeChanges() }
        defer { observing.cancel() }
        try await _Concurrency.Task.sleep(for: .milliseconds(20))

        await testbed.service.processQueue()

        try await eventually { model.capture?.status == .processed }
        #expect(model.capture?.id == queued.id)
        #expect(model.captures.map(\.transcript) == ["Buy milk"])
    }
}
