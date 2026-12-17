import Foundation

/// One Note with its Project, for the Note screen.
public struct GetNote: Query {
    public static let name = "get_note"
    public static let summary = """
        Get one Note (title and Markdown body) by its id, with its Project if it has one and the Tasks \
        generated from it.
        """
    public static let argumentDescriptions = ["note": "The Note's id, as list_notes returns it."]

    /// The Note's id.
    public var note: Note.ID

    public init(note: Note.ID) {
        self.note = note
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> NoteDetails {
        let note = try context.state.requireNote(note)
        let tasks = context.state.tasks.values
            .filter { $0.noteID == note.id && !$0.isInTrash }
            .sorted { ($0.createdAt, $0.key.number) < ($1.createdAt, $1.key.number) }
        return NoteDetails(note: note, project: note.projectID.flatMap { context.state.projects[$0] }, tasks: tasks)
    }
}

/// A Note and what it refers to.
public struct NoteDetails: Hashable, Codable, Sendable {
    public var note: Note
    /// The Note's Project; nil when it has none.
    public var project: Project?
    /// The Tasks generated from the Note (not in Trash), oldest first.
    public var tasks: [Task]

    public init(note: Note, project: Project?, tasks: [Task] = []) {
        self.note = note
        self.project = project
        self.tasks = tasks
    }
}

extension TrackerState {
    /// The Note with this id, or `notFound`.
    func requireNote(_ id: Note.ID) throws(CommandError) -> Note {
        guard let note = notes[id] else { throw .notFound("The Note") }
        if note.isInTrash { throw .inTrash("Note “\(note.title)”") }
        return note
    }

    /// Stores `note`, marking it changed now when it differs from the stored one.
    mutating func update(_ note: Note, at now: Date) -> Note {
        guard notes[note.id] != note else { return note }
        var changed = note
        changed.updatedAt = now
        notes[note.id] = changed
        return changed
    }
}
