/// Puts several Notes into a Project, or takes them out of theirs, as one change.
///
/// Not in `CommandCatalog`: an Agent has `set_note_project`.
public struct SetNotesProject: Command {
    public static let name = "set_notes_project"

    public var notes: [Note.ID]
    /// The Project key of the new Project (any case); nil takes the Notes out of their Projects.
    public var projectKey: String?

    public init(_ notes: [Note.ID], projectKey: String?) {
        self.notes = notes
        self.projectKey = projectKey
    }

    public func execute(in context: inout CommandContext) throws(CommandError) {
        guard !notes.isEmpty else { throw .validation(field: "notes", message: "Give at least one Note to move.") }
        for note in notes { _ = try SetNoteProject(note: note, projectKey: projectKey).execute(in: &context) }
    }
}
