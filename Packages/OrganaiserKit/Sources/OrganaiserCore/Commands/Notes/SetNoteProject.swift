import Foundation

/// Puts a Note into a Project, or takes it out of its Project. The Note keeps its place in the list, which is by when
/// it was written.
public struct SetNoteProject: Command {
    public static let name = "set_note_project"
    public static let summary = "Put a Note into a Project, or take it out of its Project by omitting projectKey."
    public static let argumentDescriptions = [
        "note": "The Note's id, as list_notes returns it.",
        "projectKey": "The Project key of the Project to put the Note in (any case); omit for no Project."
    ]

    /// The Note's id.
    public var note: Note.ID
    /// The Project key of the new Project (any case); nil takes the Note out of its Project.
    public var projectKey: String?

    public init(note: Note.ID, projectKey: String?) {
        self.note = note
        self.projectKey = projectKey
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Note {
        var note = try context.state.requireNote(note)
        note.projectID = try projectKey.map { key throws(CommandError) in
            try context.state.requireProject(withKey: key).id
        }
        context.state.notes[note.id] = note
        return note
    }
}
