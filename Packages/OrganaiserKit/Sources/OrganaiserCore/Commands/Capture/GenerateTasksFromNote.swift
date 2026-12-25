import Foundation

/// "Find Tasks and Events": sends a Note's title and text to the LLM, offering only `create_task` and
/// `create_event`, and keeps the Proposals with the Note as their source (a Capture with `noteID`). The name is from
/// when there were only Tasks; Agents know the command by it. Confirmed Tasks link back to the Note and,
/// unless the LLM chose another existing Project, go into the Note's Project. A failed LLM call keeps
/// the generation (status `failed`) for `retry_capture`.
public struct GenerateTasksFromNote: PreparedCommand {
    public static let name = "generate_tasks_from_note"
    public static let summary = """
        Find Tasks and Events in a Note: its title and text go to the LLM, whose Proposals wait to be confirmed \
        with confirm_proposal (Tasks then link back to the Note and go into its Project). \
        Uses the user's OpenRouter key. A failed LLM call is kept with status failed; retry it with retry_capture.
        """
    public static let argumentDescriptions = ["note": "The id of the Note, as list_notes returns it."]

    public var note: Note.ID
    /// The generation with its Proposals, made while preparing.
    var made: Capture?

    private enum CodingKeys: String, CodingKey {
        case note
    }

    public init(note: Note.ID) {
        self.note = note
    }

    public func prepared(in context: PreparationContext) async throws(CommandError) -> Self {
        let source = try context.state.requireNote(note)
        let pipeline = try context.requireCapture()
        var batch = Capture(
            id: UUID(), transcript: CaptureTools.noteText(source), createdAt: context.now, noteID: note)
        batch.record(try await pipeline.proposals(
            for: batch, in: context.state, now: context.now, timeZone: context.timeZone))
        var result = self
        result.made = batch
        return result
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Capture {
        guard let made else { throw .capture(.notSetUp) }
        _ = try context.state.requireNote(note)
        context.state.captures[made.id] = made
        return made
    }
}
