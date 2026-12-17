import Foundation
import OrganaiserCore
import Testing

/// Starting a Capture from outside the Capture screen (iPhone App Intent, widget, Control Center,
/// Siri, Action Button): the request waits until the Capture screen takes it and starts recording.
@MainActor
struct CaptureLauncherTests {
    private let chunk = Data(repeating: 0, count: 3_200)

    @Test func theCaptureLinkIsOrganaiserColonCapture() {
        #expect(CaptureLink.url.absoluteString == "organaiser://capture")
        #expect(CaptureLink.isCaptureLink(URL(string: "organaiser://capture")!))
        #expect(CaptureLink.isCaptureLink(URL(string: "ORGANAISER://Capture")!))
        #expect(!CaptureLink.isCaptureLink(URL(string: "organaiser://task/\(UUID().uuidString)")!))
        #expect(!CaptureLink.isCaptureLink(URL(string: "https://capture")!))
    }

    @Test func openingTheCaptureLinkRequestsAStartAndOtherLinksDoNot() {
        let launcher = CaptureLauncher()
        #expect(!launcher.open(URL(string: "organaiser://task/\(UUID().uuidString)")!))
        #expect(!launcher.hasPendingStart)

        #expect(launcher.open(CaptureLink.url))
        #expect(launcher.hasPendingStart)
    }

    @Test func aStartRequestStartsRecordingOnce() async throws {
        let recorder = FakeAudioRecorder()
        let launcher = CaptureLauncher()
        let model = CaptureModel(
            service: CaptureTestbed(llm: FakeCaptureLLM(replies: [])).service,
            recorder: recorder, transcriber: FakeSpeechTranscriber())

        launcher.requestStart()
        await model.startRecording(ifRequestedBy: launcher)

        #expect(model.isRecording)
        #expect(!launcher.hasPendingStart)

        await model.startRecording(ifRequestedBy: launcher)
        #expect(await recorder.startCount == 1)
    }

    @Test func withoutARequestNothingIsRecorded() async throws {
        let recorder = FakeAudioRecorder()
        let model = CaptureModel(
            service: CaptureTestbed(llm: FakeCaptureLLM(replies: [])).service,
            recorder: recorder, transcriber: FakeSpeechTranscriber())

        await model.startRecording(ifRequestedBy: CaptureLauncher())

        #expect(!model.isRecording)
        #expect(await recorder.startCount == 0)
    }

    @Test func theProposalsOfAStartedCaptureWaitInTheAppToBeConfirmed() async throws {
        let recorder = FakeAudioRecorder()
        let llm = FakeCaptureLLM(replies: [[.createTask(title: "Buy milk")]])
        let testbed = CaptureTestbed(llm: llm)
        let launcher = CaptureLauncher()
        let model = CaptureModel(
            service: testbed.service, recorder: recorder,
            transcriber: FakeSpeechTranscriber(perChunk: [.committed("Buy milk.")]))

        launcher.requestStart()
        await model.startRecording(ifRequestedBy: launcher)
        await recorder.send(chunk)
        try await eventually { model.liveTranscript.text == "Buy milk." }
        await model.stopRecording()

        // The Capture screen opened later (or after the app restarted) shows them, still pending.
        let afterRestart = CaptureTestbed(llm: llm, commands: testbed.commands, store: testbed.store)
        let reopened = CaptureModel(service: afterRestart.service)
        await reopened.load()
        #expect(reopened.capture?.proposals.map(\.title) == ["Buy milk"])
        #expect(reopened.capture?.proposals.map(\.state) == [.pending])
        #expect(try await testbed.taskTitles().isEmpty)
    }
}
