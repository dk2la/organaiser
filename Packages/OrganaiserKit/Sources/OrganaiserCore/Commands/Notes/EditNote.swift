import Foundation

/// Changes a Note's title and/or Markdown body.
public struct EditNote: Command {
    public static let name = "edit_note"
    public static let summary = """
        Change a Note's title and/or body (Markdown). Omitted fields stay as they are; the body replaces the whole \
        text, and an empty body clears it.
        """
    public static let argumentDescriptions = [
        "note": "The Note's id, as list_notes returns it.",
        "title": "The new title; omit to keep it.",
        "body": "The new text in Markdown, replacing the old one; omit to keep it, empty to clear it."
    ]

    /// The Note's id.
    public var note: Note.ID
    /// The new title; nil keeps it.
    public var title: String?
    /// The new Markdown text; nil keeps it, empty clears it.
    public var body: String?

    public init(note: Note.ID, title: String? = nil, body: String? = nil) {
        self.note = note
        self.title = title
        self.body = body
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Note {
        var note = try context.state.requireNote(note)
        if let title { note.title = try Note.validTitle(title) }
        if let body { note.body = body }
        return context.state.update(note, at: context.now)
    }
}
