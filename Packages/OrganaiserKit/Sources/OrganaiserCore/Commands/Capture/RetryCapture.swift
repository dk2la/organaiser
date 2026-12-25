import Foundation

/// Runs the failed or waiting step of a Capture again: transcribes its queued audio when it has no
/// transcript yet (only on the device that recorded it), then makes its Proposals; otherwise makes its
/// Proposals again. Pending Proposals the user did not edit are replaced; decided and edited ones stay.
/// The transcript of a dictated Note (`QueueDictation`) goes into the Note.
public struct RetryCapture: PreparedCommand {
    public static let name = "retry_capture"
    public static let summary = """
        Retry a Capture or a Task generation from a Note whose step failed or waits: transcribe its queued \
        audio (only possible on the device that recorded it) and make its Proposals, or make its Proposals \
        again. Pending Proposals that were not edited are replaced. The returned status tells what happened: \
        processed, queued (still no network), transcriptionFailed or failed (with the reason).
        """
    public static let argumentDescriptions = ["capture": "The id of the Capture, as list_captures returns it."]

    public var capture: Capture.ID
    /// What the slow work found, while preparing.
    var step: Step?

    enum Step: Sendable {
        case proposals(CapturePipeline.ProposalOutcome)
        case transcribed(String, CapturePipeline.ProposalOutcome)
        case stillOffline
        case transcriptionFailed(reason: String)
    }

    private enum CodingKeys: String, CodingKey {
        case capture
    }

    public init(capture: Capture.ID) {
        self.capture = capture
    }

    public func prepared(in context: PreparationContext) async throws(CommandError) -> Self {
        let found = try context.state.requireCapture(capture)
        let pipeline = try context.requireCapture()
        var result = self
        guard found.status.needsTranscription else {
            result.step = .proposals(try await pipeline.proposals(
                for: found, in: context.state, now: context.now, timeZone: context.timeZone))
            return result
        }
        // The text of a Note that is gone or in Trash would have nowhere to go: its audio stays.
        let note = try found.noteID.map { id throws(CommandError) in try context.state.requireNote(id) }
        let heard: CapturePipeline.TranscriptOutcome
        do {
            heard = try await pipeline.transcript(of: capture)
        } catch {
            throw .capture(error)
        }
        switch heard {
        case .heard(let text):
            var transcribed = found
            transcribed.transcript = note.map { DictationText.filled(NoteText.text(of: $0), with: text) } ?? text
            result.step = .transcribed(text, try await pipeline.proposals(
                for: transcribed, in: context.state, now: context.now, timeZone: context.timeZone))
        case .offline:
            result.step = .stillOffline
        case .failed(let reason):
            result.step = .transcriptionFailed(reason: reason)
        }
        return result
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Capture {
        var current = try context.state.requireCapture(capture)
        switch step {
        case .proposals(let outcome):
            current.record(outcome)
        case .transcribed(let text, let outcome):
            if let id = current.noteID, var note = context.state.notes[id],
               let parts = NoteText.parts(of: DictationText.filled(NoteText.text(of: note), with: text)) {
                (note.title, note.body) = parts
                _ = context.state.update(note, at: context.now)
            }
            current.transcript = text
            current.status = .transcribed
            current.record(outcome)
        case .stillOffline:
            current.status = .queued
        case .transcriptionFailed(let reason):
            current.status = .transcriptionFailed(reason: reason)
        case nil:
            throw .capture(.notSetUp)
        }
        context.state.captures[current.id] = current
        return current
    }
}
