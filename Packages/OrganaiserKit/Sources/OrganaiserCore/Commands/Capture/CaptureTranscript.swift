import Foundation

/// Keeps a transcript as a new Capture with a Note of the same words, and makes its Proposals with one LLM call. When
/// the LLM call fails, both are still kept, the Capture with status `failed`, so it can be retried.
public struct CaptureTranscript: PreparedCommand {
    public static let name = "capture_transcript"
    public static let summary = """
        Make a Capture from text, as if the user had dictated it: the text is kept as a Note, whose id is that of \
        the Capture, and the LLM turns it into \
        Proposals (Tasks, Events, Notes, a new Project only on an explicit request) that wait to be confirmed \
        with confirm_proposal. Uses the user's OpenRouter key. If the LLM call fails, the Capture is kept with \
        status failed; retry it with retry_capture.
        """
    public static let argumentDescriptions = ["transcript": "What the user said or wrote, in any language."]

    public var transcript: String
    /// The Capture with its Proposals, made while preparing.
    var made: Capture?

    private enum CodingKeys: String, CodingKey {
        case transcript
    }

    public init(transcript: String) {
        self.transcript = transcript
    }

    public func prepared(in context: PreparationContext) async throws(CommandError) -> Self {
        let text = transcript.trimmed
        guard !text.isEmpty else { throw .capture(.emptyTranscript) }
        let pipeline = try context.requireCapture()
        var capture = Capture(id: UUID(), transcript: text, createdAt: context.now)
        capture.record(try await pipeline.proposals(
            for: capture, in: context.state, now: context.now, timeZone: context.timeZone))
        var result = self
        result.made = capture
        return result
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Capture {
        guard let made else { throw .capture(.notSetUp) }
        context.state.captures[made.id] = made
        context.state.notes[made.id] = made.madeNote
        return made
    }
}
