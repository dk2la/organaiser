import Foundation

/// The Captures with their transcripts, statuses and Proposals, newest first.
public struct ListCaptures: Query {
    public static let name = "list_captures"
    public static let summary = """
        List the user's Captures (voice or typed transcripts) newest first, with their status \
        (queued, transcriptionFailed, transcribed, processed, failed), their Proposals (pending, confirmed, \
        editedAndConfirmed or discarded, and the item a confirmed one created) and the tool calls that were left \
        out. Give note to list the Task Proposals generated from that Note instead.
        """
    public static let argumentDescriptions = [
        "note": "The id of a Note: list the Task generations from it (generate_tasks_from_note) instead of Captures."
    ]

    /// The Note whose Task generations to list; nil lists the Captures of the user's words.
    public var note: Note.ID?

    public init(note: Note.ID? = nil) {
        self.note = note
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> [Capture] {
        context.state.captures(fromNote: note)
    }
}
