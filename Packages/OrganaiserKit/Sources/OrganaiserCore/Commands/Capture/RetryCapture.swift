import Foundation

/// Runs the failed or waiting step of a Capture again: transcribes its queued audio when it has no
/// transcript yet (only on the device that recorded it), then makes its Proposals; otherwise makes its
/// Proposals again. Pending Proposals the user did not edit are replaced; decided and edited ones stay.
///
/// It also cleans up the text of the Note that was made of the words, once. The transcript keeps them as they were
/// said, and a Note that the user changed meanwhile stays as it is.
public struct RetryCapture: PreparedCommand {
    public static let name = "retry_capture"
    public static let summary = """
        Retry a Capture or a search in a Note whose step failed or waits: transcribe its queued \
        audio (only possible on the device that recorded it) and make its Proposals, or make its Proposals \
        again. What was dictated is also cleaned up in its Note, unless the user changed it there. Pending \
        Proposals that were not edited are replaced. The returned status tells what happened: processed, \
        queued (still no network), transcriptionFailed or failed (with the reason).
        """
    public static let argumentDescriptions = ["capture": "The id of the Capture, as list_captures returns it."]

    public var capture: Capture.ID
    /// What the slow work found, while preparing.
    var step: Step?
    /// What came of cleaning up the text of a dictated Note; nil when there was nothing to clean up.
    var cleaning: Cleaning?

    enum Step: Sendable {
        case proposals(CapturePipeline.ProposalOutcome)
        case transcribed(String, CapturePipeline.ProposalOutcome)
        case stillOffline
        case transcriptionFailed(reason: String)
    }

    struct Cleaning: Sendable {
        /// The text of the Note when the cleaning began.
        let text: String
        let outcome: CapturePipeline.CleaningOutcome
    }

    private enum CodingKeys: String, CodingKey {
        case capture
    }

    public init(capture: Capture.ID) {
        self.capture = capture
    }

    // MARK: The slow work

    public func prepared(in context: PreparationContext) async throws(CommandError) -> Self {
        var found = try context.state.requireCapture(capture)
        let pipeline = try context.requireCapture()
        let note = try context.state.noteToWrite(of: found)
        let text = note.map(NoteText.text) ?? ""
        var result = self
        var heard: String?
        if found.status.needsTranscription {
            switch try await transcript(with: pipeline) {
            case .heard(let words): heard = words
            case .offline:
                result.step = .stillOffline
                return result
            case .failed(let reason):
                result.step = .transcriptionFailed(reason: reason)
                return result
            }
        }
        let words = heard ?? found.transcript
        if let heard {
            found.transcript = note == nil ? heard : DictationText.filled(text, with: heard)
        } else if found.isDictation, let note {
            found.transcript = CaptureTools.noteText(note)
        }
        let cleans = found.isDictation && note != nil && found.status != .processed
            && (heard != nil || DictationText.isAsSaid(words, in: text))
        let modelsWork = found
        async let cleaning = cleans ? await pipeline.cleaned(words) : nil
        let proposals = try await pipeline.proposals(
            for: modelsWork, in: context.state, now: context.now, timeZone: context.timeZone)
        result.step = heard.map { .transcribed($0, proposals) } ?? .proposals(proposals)
        result.cleaning = await cleaning.map { Cleaning(text: text, outcome: $0) }
        return result
    }

    private func transcript(
        with pipeline: CapturePipeline
    ) async throws(CommandError) -> CapturePipeline.TranscriptOutcome {
        do {
            return try await pipeline.transcript(of: capture)
        } catch {
            throw .capture(error)
        }
    }

    // MARK: Keeping it

    public func execute(in context: inout CommandContext) throws(CommandError) -> Capture {
        var current = try context.state.requireCapture(capture)
        let note = try context.state.noteToWrite(of: current)
        let entry = unfinishedEntry(of: current, in: context)
        switch step {
        case .proposals(let outcome):
            current.record(outcome)
        case .transcribed(let words, let outcome):
            current.transcript = words
            current.status = .transcribed
            current.record(outcome)
        case .stillOffline:
            current.status = .queued
        case .transcriptionFailed(let reason):
            current.status = .transcriptionFailed(reason: reason)
        case nil:
            throw .capture(.notSetUp)
        }
        if let note { write(into: note, &current, in: &context) }
        context.state.captures[current.id] = current
        if let entry { (context.entryID, context.continuedEntry) = (entry.id, entry) }
        return current
    }

    /// Puts the words or the cleaned text into the Note.
    private func write(into note: Note, _ current: inout Capture, in context: inout CommandContext) {
        let text = NoteText.text(of: note)
        var cleaned: DictationText.Cleaned?
        if case .made(let made)? = cleaning?.outcome { cleaned = made }
        var changed = text
        if case .transcribed(let words, _)? = step {
            changed = DictationText.filled(text, with: words, cleaned: cleaned)
        } else if let cleaned, text == cleaning?.text {
            changed = DictationText.cleaned(text, of: current.transcript, to: cleaned) ?? text
        }
        if case .failed(let reason)? = cleaning?.outcome,
           DictationText.isAsSaid(current.transcript, in: changed) {
            current.status = .failed(reason: reason)
        }
        guard changed != text, let parts = NoteText.parts(of: changed) else { return }
        var filled = note
        (filled.title, filled.body) = parts
        _ = context.state.update(filled, at: context.now)
    }

    /// The entry of a dictation that was saved just now and is as it was left: this work is a part of it, so undoing it
    /// takes back all.
    private func unfinishedEntry(of capture: Capture, in context: CommandContext) -> ActivityEntry? {
        guard capture.noteID == capture.id, !capture.isLeft(at: context.now) else { return nil }
        let records = [context.state.notes[capture.id].map(TrackerRecord.note), .capture(capture)].compactMap(\.self)
        return context.state.activityLog.last { entry in
            guard entry.actor == context.actor, entry.marks.count == records.count,
                  entry.touches(.capture, capture.id) else { return false }
            let changes = entry.changes
            return records.allSatisfy { record in
                changes.contains { $0.before == nil && $0.after?.isSame(as: record) == true }
            }
        }
    }
}

private extension TrackerState {
    /// The Note of a Capture. Without it the text of waiting audio would have nowhere to go: the audio stays then. A
    /// Capture that has its words and names no Note can do without.
    func noteToWrite(of capture: Capture) throws(CommandError) -> Note? {
        if capture.noteID == nil, !capture.status.needsTranscription {
            return notes[capture.id].flatMap { $0.isInTrash ? nil : $0 }
        }
        return try requireNote(capture.noteID ?? capture.id)
    }
}
