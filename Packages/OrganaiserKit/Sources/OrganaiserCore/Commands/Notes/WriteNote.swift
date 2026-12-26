import Foundation

/// Saves what the user has written in a Note so far, as one text (see `NoteText`). A Note that is not there yet is
/// created, one that went to Trash meanwhile comes back, and one without any text is not kept: it is removed without
/// going to Trash.
///
/// Text is saved many times while the user writes. All saves of one `stretch` are one entry in the Activity log, which
/// undoes them together. When someone else changed the Note in between, a new entry begins.
///
/// Not in `CommandCatalog`: an Agent has `create_note` and `edit_note`.
public struct WriteNote: Command {
    public static let name = "write_note"

    public var note: Note.ID
    public var text: String
    /// The Project of a Note that is created; an existing one stays where it is.
    public var projectID: Project.ID?
    /// The stretch of writing: the id of its entry in the Activity log.
    public var stretch: UUID

    public init(note: Note.ID, text: String, projectID: Project.ID? = nil, stretch: UUID) {
        self.note = note
        self.text = text
        self.projectID = projectID
        self.stretch = stretch
    }

    public func execute(in context: inout CommandContext) -> WrittenNote {
        let stored = context.state.notes[note]
        let started = context.state.activityLog.last { $0.id == self.stretch }
        let change = started.flatMap { Self.change(of: note, in: $0) }
        var stretch = stretch
        if let started {
            if let change, Self.isSame(change.after, stored), started.actor == context.actor {
                context.continuedEntry = started
            } else {
                stretch = context.newID()
            }
        }
        context.entryID = stretch

        let before = context.continuedEntry == nil ? stored : change?.before?.note
        let written = written(over: stored, before: before, in: context)
        context.state.notes[note] = written
        return WrittenNote(note: written, stretch: stretch)
    }

    /// The Note with the text; nil when there is no text.
    private func written(over stored: Note?, before: Note?, in context: CommandContext) -> Note? {
        guard let (title, body) = NoteText.parts(of: text) else { return nil }
        // Back to what it was before this stretch: then nothing happened.
        if let before, before.title == title, before.body == body { return before }
        guard var note = stored ?? before else {
            // The Project may be gone by now; the text must not be lost with it.
            let project = projectID.flatMap { context.state.projects[$0]?.isInTrash == false ? $0 : nil }
            return Note(id: note, title: title, body: body, projectID: project, createdAt: context.now)
        }
        guard note.title != title || note.body != body || note.isInTrash else { return note }
        if note.isInTrash {
            // The Project may have gone to Trash with it.
            note.projectID = note.projectID.flatMap { context.state.projects[$0]?.isInTrash == false ? $0 : nil }
            note.deletedAt = nil
            note.deletedWithProject = nil
        }
        note.title = title
        note.body = body
        note.updatedAt = context.now
        return note
    }

    /// Dates lose their fractions on the way through iCloud.
    private static func isSame(_ logged: TrackerRecord?, _ stored: Note?) -> Bool {
        guard let logged, let stored else { return logged == nil && stored == nil }
        return logged.isSame(as: .note(stored))
    }

    private static func change(of note: Note.ID, in entry: ActivityEntry) -> RecordChange? {
        guard entry.touches(.note, note) else { return nil }
        return entry.changes.first { ($0.after ?? $0.before)?.note?.id == note }
    }
}

/// What `WriteNote` saved.
public struct WrittenNote: Hashable, Codable, Sendable {
    /// nil when there was no text, so that no Note was kept.
    public var note: Note?
    /// The stretch to go on with: another one than asked for when someone else changed the Note in between.
    public var stretch: UUID
}
