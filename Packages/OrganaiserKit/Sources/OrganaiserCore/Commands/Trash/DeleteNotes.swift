/// Moves several Notes to Trash as one change, each the way `DeleteNote` does.
///
/// Not in `CommandCatalog`: an Agent has `delete_note`.
public struct DeleteNotes: Command {
    public static let name = "delete_notes"

    public var notes: [Note.ID]

    public init(_ notes: [Note.ID]) {
        self.notes = notes
    }

    public func execute(in context: inout CommandContext) throws(CommandError) {
        guard !notes.isEmpty else { throw .validation(field: "notes", message: "Give at least one Note to delete.") }
        for note in notes { _ = try DeleteNote(note: note).execute(in: &context) }
    }
}
