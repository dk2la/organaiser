import Foundation

/// Moves a Note to Trash. It leaves the Notes list and search.
public struct DeleteNote: Command {
    public static let name = "delete_note"
    public static let summary = """
        Delete a Note: move it to Trash, where it can be restored (restore_from_trash) or deleted permanently.
        """
    public static let argumentDescriptions = ["note": "The Note's id, as list_notes returns it."]

    public var note: Note.ID

    public init(note: Note.ID) {
        self.note = note
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Note {
        var deleted = try context.state.requireNote(note)
        deleted.deletedAt = context.now
        deleted.deletedWithProject = nil
        context.state.notes[deleted.id] = deleted
        return deleted
    }
}
