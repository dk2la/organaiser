import Foundation

/// Why a Capture step failed. Messages are user-facing English.
public enum CaptureError: Error, Hashable, Sendable, LocalizedError {
    case emptyTranscript
    /// The LLM call failed; the Capture is kept with status `failed` and can be retried.
    case proposalsFailed(String)
    case captureNotFound
    case proposalNotFound
    /// The Proposal was already confirmed or discarded.
    case alreadyDecided(ProposalState)
    /// The Proposal lacks what the other type needs, e.g. a Note cannot become a Deadline.
    case cannotChangeType(from: ProposalType, into: ProposalType)
    /// Applying the Proposal failed in the command layer; it stays pending.
    case command(CommandError)
    /// The Capture could not be loaded or saved.
    case storageFailed(String)
    /// Transcribing the queued audio failed; the audio is kept and the Capture can be retried.
    case transcriptionFailed(String)
    /// The speech recognition service could not be reached; the Capture stays queued.
    case offline
    /// The Capture's audio is being transcribed right now.
    case alreadyTranscribing
    /// The Capture's audio waits on the device that recorded it; only that device can transcribe it.
    case audioOnAnotherDevice
    /// This app has no Capture pipeline (LLM and speech recognition).
    case notSetUp

    public var errorDescription: String? {
        switch self {
        case .emptyTranscript: "The transcript is empty."
        case .proposalsFailed(let reason): "Could not make Proposals: \(reason)"
        case .captureNotFound: "The Capture was not found."
        case .proposalNotFound: "The Proposal was not found."
        case .alreadyDecided(let state): "The Proposal was already \(state.readableName)."
        case .cannotChangeType(let type, let other):
            "\(type.nameWithArticle.prefix(1).uppercased() + type.nameWithArticle.dropFirst()) Proposal "
                + "cannot become \(other.nameWithArticle)."
        case .command(let error): error.localizedDescription
        case .storageFailed(let reason): "Could not save the change: \(reason)"
        case .transcriptionFailed(let reason): "Could not transcribe the audio: \(reason)"
        case .alreadyTranscribing: "The audio is being transcribed."
        case .offline: "There is no network. The audio is kept and transcribed when the network returns."
        case .audioOnAnotherDevice:
            "The audio is on the device that recorded it. It is transcribed there when that device is online."
        case .notSetUp: "Capture is not set up in this app."
        }
    }
}

/// The app's way into the Capture commands: every step runs as a command
/// as the user, so it is logged, undoable, synced and open to the Agent. The service adds what belongs to
/// this device: queued audio (saved before its Capture, deleted once transcribed) and the user-facing
/// errors of a failed step.
public actor CaptureService {
    let commands: CommandLayer

    public init(commands: CommandLayer) {
        self.commands = commands
    }

    var pipeline: CapturePipeline {
        get throws(CaptureError) {
            guard let pipeline = commands.capturePipeline else { throw .notSetUp }
            return pipeline
        }
    }

    /// Runs the failed or waiting step of a Capture again: transcribes its audio when it has no
    /// transcript yet, otherwise makes its Proposals again (pending ones are replaced; decided ones
    /// and ones the user edited are kept).
    public func retry(_ captureID: Capture.ID) async throws(CaptureError) -> Capture {
        let retried = try await run(RetryCapture(capture: captureID))
        await deleteAudioIfTranscribed(retried)
        return try Self.checked(retried)
    }

    /// Runs the Proposal's command as the user and records the created item on the Capture.
    public func confirm(_ proposalID: Proposal.ID, in captureID: Capture.ID) async throws(CaptureError) -> Capture {
        try await run(ConfirmProposal(capture: captureID, proposal: proposalID))
    }

    /// Drops the Proposal: nothing is created.
    public func discard(_ proposalID: Proposal.ID, in captureID: Capture.ID) async throws(CaptureError) -> Capture {
        try await run(DiscardProposal(capture: captureID, proposal: proposalID))
    }

    /// Sends the Note's title and text to the LLM, offering only `create_task` and `create_event`, and keeps
    /// the Proposals with the Note as their source. A failed LLM call keeps the record
    /// (status `failed`) for `retry`.
    public func findTasksAndEvents(inNote noteID: Note.ID) async throws(CaptureError) -> Capture {
        try Self.checked(try await run(GenerateTasksFromNote(note: noteID)))
    }

    /// What was found in this Note, and the Capture it was made of, newest first.
    public func proposals(inNote noteID: Note.ID) async throws(CaptureError) -> [Capture] {
        try await run(ListCaptures(note: noteID))
    }

    /// Runs a Capture command as the user; its Capture errors come back as they are.
    func run<C: Command>(_ command: C) async throws(CaptureError) -> C.Output {
        do {
            return try await commands.execute(command, as: .user)
        } catch .capture(let error) {
            throw error
        } catch {
            throw .command(error)
        }
    }

    /// The Capture, or the error of the step that failed on it.
    private static func checked(_ capture: Capture) throws(CaptureError) -> Capture {
        switch capture.status {
        case .failed(let reason): throw .proposalsFailed(reason)
        case .transcriptionFailed(let reason): throw .transcriptionFailed(reason)
        case .queued: throw .offline
        case .transcribed, .processed: return capture
        }
    }

    /// Deletes the queued audio once its transcript is kept.
    func deleteAudioIfTranscribed(_ capture: Capture) async {
        guard !capture.status.needsTranscription, let pipeline = try? pipeline else { return }
        try? await pipeline.audio.deleteAudio(for: capture.id)
    }
}
