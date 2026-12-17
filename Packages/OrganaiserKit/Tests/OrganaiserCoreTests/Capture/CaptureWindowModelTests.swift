import Foundation
import OrganaiserCore
import Testing

/// The Mac Capture window opened by the global hotkey or the menu bar icon: it records straight
/// away and runs the same Capture flow. The microphone, STT and LLM are fakes.
@MainActor
struct CaptureWindowModelTests {
    private let chunk = Data(repeating: 0, count: 3_200)

    @Test func openingTheWindowStartsRecordingAtOnce() async throws {
        let recorder = FakeAudioRecorder()
        let window = CaptureWindowModel(capture: CaptureModel(
            service: CaptureTestbed(llm: FakeCaptureLLM(replies: [])).service,
            recorder: recorder, transcriber: FakeSpeechTranscriber()))

        await window.open()

        #expect(window.isOpen)
        #expect(window.capture.isRecording)
        #expect(await recorder.startCount == 1)
    }

    @Test func theHotkeyWhileRecordingStopsAndShowsTheProposals() async throws {
        let recorder = FakeAudioRecorder()
        let window = CaptureWindowModel(capture: CaptureModel(
            service: CaptureTestbed(llm: FakeCaptureLLM(replies: [[.createTask(title: "Buy milk")]])).service,
            recorder: recorder,
            transcriber: FakeSpeechTranscriber(perChunk: [.partial("Buy")], final: [.committed("Buy milk.")])))

        await window.hotkeyPressed()
        await recorder.send(chunk)
        try await eventually { window.capture.liveTranscript.text == "Buy" }
        await window.hotkeyPressed()

        #expect(window.isOpen)
        #expect(!window.capture.isRecording)
        #expect(window.capture.capture?.proposals.map(\.title) == ["Buy milk"])
        #expect(await recorder.startCount == 1)
    }

    @Test func closingWhileRecordingKeepsWhatWasSaid() async throws {
        let recorder = FakeAudioRecorder()
        let llm = FakeCaptureLLM(replies: [[.createTask(title: "Buy milk")]])
        let window = CaptureWindowModel(capture: CaptureModel(
            service: CaptureTestbed(llm: llm).service,
            recorder: recorder,
            transcriber: FakeSpeechTranscriber(perChunk: [.committed("Buy milk.")])))

        await window.open()
        await recorder.send(chunk)
        try await eventually { window.capture.liveTranscript.text == "Buy milk." }
        await window.close()

        #expect(!window.isOpen)
        #expect(await recorder.isRecording == false)
        #expect(await llm.requests.map(\.transcript) == ["Buy milk."])
    }

    @Test func withoutVoiceInputTheWindowOpensForTypedText() async throws {
        let window = CaptureWindowModel(capture: CaptureModel(
            service: CaptureTestbed(llm: FakeCaptureLLM(replies: [])).service))

        await window.hotkeyPressed()

        #expect(window.isOpen)
        #expect(!window.capture.isRecording)
        #expect(window.capture.errorMessage == nil)
    }
}
