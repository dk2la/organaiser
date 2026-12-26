import Foundation

/// The flat list of Notes, most recently changed first. Optionally only the Notes of one Project,
/// or only Notes without a Project, and only Notes containing some text.
public struct ListNotes: Query {
    public static let name = "list_notes"
    public static let summary = """
        List or search Notes (title, Markdown body, Project), most recently changed first. Optionally filter by \
        one Project or by Notes without a Project (not both), and by text.
        """
    public static let argumentDescriptions = [
        "projectKey": "Only the Notes of the Project with this Project key (any case).",
        "withoutProject": "true shows only Notes without a Project.",
        "text": "Only Notes whose title or body contains every word of this text (ignoring case and accents)."
    ]

    /// Only the Notes of the Project with this Project key (any case).
    public var projectKey: String?
    /// `true` shows only Notes without a Project.
    public var withoutProject: Bool?
    /// Only Notes whose title or body contains every word of this text, ignoring case and accents.
    public var text: String?

    public init(projectKey: String? = nil, withoutProject: Bool? = nil, text: String? = nil) {
        self.projectKey = projectKey
        self.withoutProject = withoutProject
        self.text = text
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> [Note] {
        let onlyWithoutProject = withoutProject ?? false
        if projectKey != nil && onlyWithoutProject {
            throw .validation(
                field: "withoutProject", message: "Filter Notes by a Project or by Notes without a Project, not both.")
        }
        let project = try projectKey.map { key throws(CommandError) in try context.state.requireProject(withKey: key) }
        let words = (text ?? "").foldedWords
        let texts = context.searchTexts

        return context.state.notes.values
            .filter { !$0.isInTrash }
            .filter { note in
                if let project { return note.projectID == project.id }
                return !onlyWithoutProject || note.projectID == nil
            }
            .filter { words.isEmpty || texts.texts(of: $0).contains(every: words) }
            .sorted(by: Note.mostRecentlyChangedFirst)
    }
}

/// How many Notes `ListNotes` would list, for the sidebar. It is not in `CommandCatalog`.
struct CountNotes: Query {
    static let name = "count_notes"

    func execute(in context: inout CommandContext) throws(CommandError) -> Int {
        context.state.notes.values.count { !$0.isInTrash }
    }
}

extension Note {
    /// Orders Notes by their last change, newest first.
    static func mostRecentlyChangedFirst(_ lhs: Note, _ rhs: Note) -> Bool {
        (lhs.updatedAt, lhs.createdAt, lhs.id.uuidString) > (rhs.updatedAt, rhs.createdAt, rhs.id.uuidString)
    }
}
