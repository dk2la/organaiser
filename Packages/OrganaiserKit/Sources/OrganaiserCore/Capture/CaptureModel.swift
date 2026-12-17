import Foundation
import Observation

/// The Capture screen as it sees the pipeline: a spoken, typed or pasted transcript goes in, the
/// latest Capture's Proposals come out as cards the user confirms or discards.
/// Voice: `startRecording()` shows `liveTranscript` while the user speaks; `stopRecording()` waits
/// for the last words and sends the final transcript into the same Proposal flow as typed text.
@MainActor
@Observable
public final class CaptureModel {
    private let service: CaptureService
    private let recorder: (any AudioRecorder)?
    private let transcriber: (any SpeechTranscriber)?
    private var recording: _Concurrency.Task<Void, Never>?

    /// The text to make Proposals from.
    public var transcript = ""
    /// The Capture whose Proposals are shown.
    public private(set) var capture: Capture?
    /// True while the LLM call runs.
    public private(set) var isMakingProposals = false
    /// The last error, user-facing; cleared by the next successful step.
    public private(set) var errorMessage: String?
    /// Proposals being confirmed or discarded right now.
    public private(set) var busyProposals: Set<Proposal.ID> = []

    /// True from `startRecording()` until the recording stops or fails.
    public private(set) var isRecording = false
    /// True after `stopRecording()` while the service settles the last words.
    public private(set) var isFinishingRecording = false
    /// What the user said so far in the current recording.
    public private(set) var liveTranscript = LiveTranscript()
    /// True when the user turned microphone access off; the screen offers a way to the system setting.
    public private(set) var isMicrophoneDenied = false

    public static let microphoneDeniedMessage =
        "Organaiser may not use the microphone. Allow it in the system's Privacy settings, then try again."
    public static let nothingHeardMessage = "Nothing was heard. Try again a little closer to the microphone."

    /// - Parameters:
    ///   - recorder, transcriber: voice input; without them the screen takes typed text only.
    public init(
        service: CaptureService,
        recorder: (any AudioRecorder)? = nil,
        transcriber: (any SpeechTranscriber)? = nil
    ) {
        self.service = service
        self.recorder = recorder
        self.transcriber = transcriber
    }

    /// True when this screen has voice input.
    public var canRecord: Bool { recorder != nil && transcriber != nil }

    /// True when the shown Capture failed and can be sent again.
    public var canRetry: Bool {
        if case .failed = capture?.status { return !isMakingProposals }
        return false
    }

    /// Shows the latest Capture, e.g. when the screen opens.
    public func load() async {
        do {
            capture = try await service.captures().first
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Asks for the microphone, then records and transcribes until `stopRecording()`.
    public func startRecording() async {
        guard let recorder, let transcriber, !isRecording, recording == nil, !isMakingProposals else { return }
        errorMessage = nil
        guard await recorder.requestPermission() else {
            isMicrophoneDenied = true
            errorMessage = Self.microphoneDeniedMessage
            return
        }
        isMicrophoneDenied = false
        let audio: AsyncThrowingStream<Data, Error>
        do {
            audio = try await recorder.start()
        } catch {
            errorMessage = "Could not start recording: \(error.localizedDescription)"
            return
        }
        liveTranscript = LiveTranscript()
        isRecording = true
        let updates = transcriber.transcribe(audio)
        recording = _Concurrency.Task { [weak self] in
            do {
                for try await update in updates {
                    self?.liveTranscript.apply(update)
                }
            } catch {
                await recorder.stop()
                self?.recordingFailed(error)
            }
        }
    }

    /// Stops recording, waits for the last words and makes Proposals from the whole transcript.
    public func stopRecording() async {
        guard isRecording, let recorder, let recording else { return }
        isFinishingRecording = true
        await recorder.stop()
        await recording.value
        isFinishingRecording = false
        // A failure while finishing was already reported by `recordingFailed`.
        guard isRecording else { return }
        isRecording = false
        self.recording = nil
        let text = liveTranscript.text
        guard !text.isEmpty else {
            errorMessage = Self.nothingHeardMessage
            return
        }
        await makeProposals(from: text)
    }

    /// Ends a recording whose audio or transcription failed. The words heard so far go into the
    /// transcript field, so nothing said is lost: the user can send them as typed text.
    private func recordingFailed(_ error: any Error) {
        isRecording = false
        recording = nil
        errorMessage = error.localizedDescription
        if !liveTranscript.isEmpty { transcript = liveTranscript.text }
    }

    /// Makes Proposals from `transcript`. The field is cleared once the Capture is kept.
    public func submit() async {
        guard await makeProposals(from: transcript) else { return }
        transcript = ""
    }

    /// Keeps a Capture of `text` and shows its Proposals; false when nothing was kept.
    @discardableResult
    private func makeProposals(from text: String) async -> Bool {
        guard !isMakingProposals else { return false }
        isMakingProposals = true
        defer { isMakingProposals = false }
        do {
            capture = try await service.capture(transcript: text)
            errorMessage = nil
            return true
        } catch {
            errorMessage = error.localizedDescription
            // A failed LLM call still keeps the Capture: show it so it can be retried.
            if case CaptureError.proposalsFailed = error {
                capture = try? await service.captures().first
                return true
            }
            return false
        }
    }

    /// Sends the shown Capture to the LLM again.
    public func retry() async {
        guard let capture, !isMakingProposals else { return }
        isMakingProposals = true
        defer { isMakingProposals = false }
        do {
            self.capture = try await service.retry(capture.id)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
            self.capture = (try? await service.captures())?.first { $0.id == capture.id } ?? capture
        }
    }

    /// Applies the Proposal as the user.
    public func confirm(_ proposal: Proposal) async {
        await decide(proposal) { service, proposalID, captureID in
            try await service.confirm(proposalID, in: captureID)
        }
    }

    /// Replaces what the Proposal will run with the user's edit; it is applied as edited.
    public func edit(_ proposal: Proposal, to command: ProposedCommand) async {
        await decide(proposal) { service, proposalID, captureID in
            try await service.edit(proposalID, in: captureID, to: command)
        }
    }

    /// Makes the Proposal another type, carrying over its shared fields.
    public func changeType(of proposal: Proposal, to type: ProposalType) async {
        await decide(proposal) { service, proposalID, captureID in
            try await service.changeType(of: proposalID, in: captureID, to: type)
        }
    }

    /// The Projects and calendars the Proposal editor offers.
    public func editingChoices() async -> ProposalEditingChoices {
        await service.editingChoices()
    }

    /// Drops the Proposal.
    public func discard(_ proposal: Proposal) async {
        await decide(proposal) { service, proposalID, captureID in
            try await service.discard(proposalID, in: captureID)
        }
    }

    private func decide(
        _ proposal: Proposal,
        _ step: (CaptureService, Proposal.ID, Capture.ID) async throws -> Capture
    ) async {
        guard let capture, busyProposals.insert(proposal.id).inserted else { return }
        defer { busyProposals.remove(proposal.id) }
        do {
            self.capture = try await step(service, proposal.id, capture.id)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
