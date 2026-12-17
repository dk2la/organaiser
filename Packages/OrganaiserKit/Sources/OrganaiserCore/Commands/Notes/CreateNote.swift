import Foundation

/// Creates a Note: a title and Markdown text, optionally in a Project.
public struct CreateNote: Command, Hashable {
    public static let name = "create_note"
    public static let summary = """
        Create a Note: a title and a body in Markdown, optionally in a Project. Notes live in one flat list.
        """
    public static let argumentDescriptions = [
        "title": "The Note's title.",
        "body": "The Note's text in Markdown; omit for an empty Note.",
        "projectKey": "The Project key of the Project to put the Note in (any case); omit for no Project."
    ]

    public var title: String
    /// The text in Markdown; nil for an empty Note.
    public var body: String?
    /// The Project key of the Project to put the Note in (any case); nil for no Project.
    public var projectKey: String?

    public init(title: String, body: String? = nil, projectKey: String? = nil) {
        self.title = title
        self.body = body
        self.projectKey = projectKey
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Note {
        let title = try Note.validTitle(title)
        let project = try projectKey.map { key throws(CommandError) in try context.state.requireProject(withKey: key) }

        let note = Note(
            id: context.newID(), title: title, body: body ?? "", projectID: project?.id, createdAt: context.now)
        context.state.notes[note.id] = note
        return note
    }
}

extension Note {
    /// `title` trimmed, or a validation error when it is empty.
    static func validTitle(_ title: String) throws(CommandError) -> String {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw .validation(field: "title", message: "A Note needs a title.") }
        return title
    }
}
