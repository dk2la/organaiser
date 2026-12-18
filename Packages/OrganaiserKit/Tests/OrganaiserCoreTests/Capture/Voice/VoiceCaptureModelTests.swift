import Foundation
import OrganaiserCore
import Testing

/// Capture by voice on the Capture screen: the microphone and the STT service are fakes.
@MainActor
struct VoiceCaptureModelTests {
    private let chunk = Data(repeating: 0, count: 3_200)

    @Test func theLiveTranscriptGrowsWhileTheUserSpeaksAndStoppingMakesProposals() async throws {
        let recorder = FakeAudioRecorder()
        let transcriber = FakeSpeechTranscriber(
            perChunk: [.partial("Купить"), .committed("Купить молоко."), .partial("and call")],
            final: [.committed("and call mum.")])
        let llm = FakeCaptureLLM(replies: [[.createTask(title: "Купить молоко"), .createTask(title: "Call mum")]])
        let model = CaptureModel(
            service: CaptureTestbed(llm: llm).service, recorder: recorder, transcriber: transcriber)

        await model.startRecording()
        #expect(model.isRecording)

        await recorder.send(chunk)
        try await eventually { model.liveTranscript.text == "Купить" }
        await recorder.send(chunk)
        await recorder.send(chunk)
        try await eventually { model.liveTranscript.text == "Купить молоко. and call" }

        await model.stopRecording()

        #expect(!model.isRecording)
        #expect(await recorder.isRecording == false)
        #expect(await llm.requests.map(\.transcript) == ["Купить молоко. and call mum."])
        #expect(model.capture?.transcript == "Купить молоко. and call mum.")
        #expect(model.capture?.proposals.map(\.title) == ["Купить молоко", "Call mum"])
        #expect(model.errorMessage == nil)
        #expect(transcriber.receivedBytes == 3 * chunk.count)
    }

    @Test func aDeniedMicrophoneExplainsHowToAllowItAndRecordsNothing() async throws {
        let recorder = FakeAudioRecorder(permission: false)
        let model = CaptureModel(
            service: CaptureTestbed(llm: FakeCaptureLLM(replies: [])).service,
            recorder: recorder, transcriber: FakeSpeechTranscriber())

        await model.startRecording()

        #expect(!model.isRecording)
        #expect(model.isMicrophoneDenied)
        #expect(model.errorMessage == CaptureModel.microphoneDeniedMessage)
        #expect(await recorder.startCount == 0)
    }

    @Test func aTranscriptionFailureStopsRecordingAndShowsTheError() async throws {
        let recorder = FakeAudioRecorder()
        let model = CaptureModel(
            service: CaptureTestbed(llm: FakeCaptureLLM(replies: [])).service,
            recorder: recorder, transcriber: FakeSpeechTranscriber(failure: .missingAPIKey))

        await model.startRecording()
        try await eventually { !model.isRecording }

        #expect(model.errorMessage == "There is no ElevenLabs API key. Add yours in Settings > Capture.")
        #expect(await recorder.isRecording == false)
        #expect(model.capture == nil)
    }

    @Test func wordsHeardBeforeAFailureAreKeptInTheTranscriptField() async throws {
        let recorder = FakeAudioRecorder()
        let transcriber = FakeSpeechTranscriber(
            perChunk: [.committed("Buy milk.")],
            failure: .service(kind: "transcriber_error", message: "Boom"), failAfterChunks: 1)
        let model = CaptureModel(
            service: CaptureTestbed(llm: FakeCaptureLLM(replies: [])).service,
            recorder: recorder, transcriber: transcriber)

        await model.startRecording()
        await recorder.send(chunk)
        await recorder.send(chunk)
        try await eventually { !model.isRecording }

        #expect(model.errorMessage == "Speech recognition failed: Boom.")
        #expect(model.transcript == "Buy milk.")
    }

    @Test func stoppingWithNothingHeardMakesNoCapture() async throws {
        let llm = FakeCaptureLLM(replies: [])
        let model = CaptureModel(
            service: CaptureTestbed(llm: llm).service,
            recorder: FakeAudioRecorder(), transcriber: FakeSpeechTranscriber())

        await model.startRecording()
        await model.stopRecording()

        #expect(model.errorMessage == "Nothing was heard. Try again a little closer to the microphone.")
        #expect(model.capture == nil)
        #expect(await llm.requests.isEmpty)
    }

    @Test func aScreenWithoutVoiceInputCannotRecord() {
        let model = CaptureModel(service: CaptureTestbed(llm: FakeCaptureLLM(replies: [])).service)
        #expect(!model.canRecord)
    }
}

/// Waits until `condition` holds (other tasks get to run), failing after about a second.
@MainActor
func eventually(_ condition: @MainActor () -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async throws {
    for _ in 0..<200 {
        if condition() { return }
        try await _Concurrency.Task.sleep(for: .milliseconds(5))
    }
    Issue.record("Condition never held", sourceLocation: sourceLocation)
}
