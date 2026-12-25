import Foundation
import Observation

/// The Capture screen as it sees the pipeline: a spoken, typed or pasted transcript goes in, the
/// latest Capture's Proposals come out as cards the user confirms or discards.
/// Voice: `startRecording()` shows `liveTranscript` while the user speaks; `stopRecording()` waits
/// for the last words and sends the final transcript into the same Proposal flow as typed text.
/// Without a network the recording goes on and is queued on stop; `captures` lists every
/// Capture with its status, and `observeChanges()` follows queued Captures processed in the background.
@MainActor
@Observable
public final class CaptureModel {
    private let service: CaptureService
    private let recorder: (any AudioRecorder)?
    private let transcriber: (any SpeechTranscriber)?
    private var recording: _Concurrency.Task<Void, Never>?
    /// Reads the microphone, keeps the audio and passes it on to the transcriber.
    private var listening: _Concurrency.Task<Void, Never>?
    /// The audio of the current recording, kept so it can be queued if the network fails.
    private var recordedAudio = Data()

    /// The text to make Proposals from.
    public var transcript = ""
    /// The Capture whose Proposals are shown.
    public private(set) var capture: Capture?
    /// Every Capture, from all devices, newest first.
    public private(set) var captures: [Capture] = []
    /// Something the user should know that is not an error, e.g. that a Capture was queued.
    public private(set) var noticeMessage: String?
    /// True when the speech recognition service could not be reached during the current recording:
    /// the recording goes on and is queued when it stops.
    public private(set) var isRecordingOffline = false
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
    public static let queuedMessage =
        "There is no network. The Capture is queued and will be transcribed when the network returns."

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

    /// True when the shown Capture failed, or still waits for the network, and can be sent again.
    public var canRetry: Bool {
        guard let status = capture?.status, !isMakingProposals else { return false }
        return status.failureReason != nil || status == .queued
    }

    /// Lists the Captures and shows the latest one, e.g. when the screen opens.
    public func load() async {
        do {
            captures = try await service.captures()
            capture = captures.first
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Shows this Capture's transcript, status and Proposals.
    public func select(_ capture: Capture) {
        self.capture = captures.first { $0.id == capture.id } ?? capture
        errorMessage = nil
        noticeMessage = nil
    }

    /// Keeps the list and the shown Capture up to date while the screen is open, e.g. when queued
    /// Captures are processed in the background. Runs until the calling task is cancelled.
    public func observeChanges() async {
        for await _ in await service.changes() {
            await refresh()
        }
    }

    /// Reloads the list; the shown Capture stays shown with its latest state.
    private func refresh() async {
        guard let latest = try? await service.captures() else { return }
        captures = latest
        if let shown = capture {
            capture = latest.first { $0.id == shown.id } ?? shown
        } else {
            capture = latest.first
        }
    }

    /// Starts recording when `launcher` has a pending request, and takes the request.
    public func startRecording(ifRequestedBy launcher: Launcher) async {
        guard launcher.takePendingStart() else { return }
        await startRecording()
    }

    /// Asks for the microphone, then records and transcribes until `stopRecording()`.
    public func startRecording() async {
        guard let recorder, let transcriber, !isRecording, recording == nil, !isMakingProposals else { return }
        errorMessage = nil
        noticeMessage = nil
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
        recordedAudio = Data()
        isRecordingOffline = false
        isRecording = true
        let (heard, feed) = AsyncThrowingStream<Data, Error>.makeStream()
        listening = _Concurrency.Task { [weak self] in
            do {
                for try await chunk in audio {
                    self?.recordedAudio.append(chunk)
                    feed.yield(chunk)
                }
                feed.finish()
            } catch {
                feed.finish(throwing: error)
            }
        }
        let updates = transcriber.transcribe(heard)
        recording = _Concurrency.Task { [weak self] in
            do {
                for try await update in updates {
                    self?.liveTranscript.apply(update)
                }
            } catch SpeechTranscriberError.connectionFailed {
                // No network: keep recording; the audio is queued when the user stops.
                self?.isRecordingOffline = true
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
        await listening?.value
        isFinishingRecording = false
        // A failure while finishing was already reported by `recordingFailed`.
        guard isRecording else { return }
        isRecording = false
        self.recording = nil
        listening = nil
        let audio = recordedAudio
        recordedAudio = Data()
        if isRecordingOffline {
            isRecordingOffline = false
            await queue(audio)
            return
        }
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
        isRecordingOffline = false
        recording = nil
        listening = nil
        recordedAudio = Data()
        errorMessage = error.localizedDescription
        if !liveTranscript.isEmpty { transcript = liveTranscript.text }
    }

    /// Keeps a recording made without a network as a queued Capture.
    private func queue(_ audio: Data) async {
        guard !audio.isEmpty else {
            errorMessage = Self.nothingHeardMessage
            return
        }
        do {
            capture = try await service.queue(audio: audio)
            noticeMessage = Self.queuedMessage
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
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
        noticeMessage = nil
        defer { isMakingProposals = false }
        do {
            capture = try await service.capture(transcript: text)
            errorMessage = nil
            await refresh()
            return true
        } catch {
            errorMessage = error.localizedDescription
            // A failed LLM call still keeps the Capture: show it so it can be retried.
            if case CaptureError.proposalsFailed = error {
                capture = try? await service.captures().first
                await refresh()
                return true
            }
            return false
        }
    }

    /// Runs the shown Capture's failed or waiting step again: transcription of queued audio, or the LLM call.
    public func retry() async {
        guard let capture, !isMakingProposals else { return }
        isMakingProposals = true
        noticeMessage = nil
        defer { isMakingProposals = false }
        do {
            self.capture = try await service.retry(capture.id)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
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
