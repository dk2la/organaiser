import Foundation
import OrganaiserCore

/// What a Trash row shows, split so the view can set the key in the monospace Task key style apart from
/// the title (prototype: Type | key + Title | Deleted). Plain data, so it can be tested without rendering.
public struct TrashRowContent: Hashable, Sendable {
    /// "Task", "Note" or "Project".
    public var typeName: String
    /// The SF Symbol for the item type.
    public var systemImage: String
    /// The Task key (ORG-3) or Project key (ORG); nil for a Note.
    public var key: String?
    /// The Task's or Note's title, or the Project's name.
    public var title: String
    /// Secondary text after the title: "in ORG" for an item of a Project, "with 3 Tasks, 1 Note" for a Project.
    public var context: String?
    public var deletedAt: Date

    public init(_ entry: TrashEntry) {
        typeName = entry.kind.name
        systemImage = Self.systemImage(entry.kind)
        key = entry.key
        title = entry.title
        deletedAt = entry.deletedAt
        switch entry.kind {
        case .project:
            context = "with \(Self.count(entry.taskCount, "Task")), \(Self.count(entry.noteCount, "Note"))"
        case .task, .note:
            context = entry.projectKey.map { "in \($0)" }
        }
    }

    private static func systemImage(_ kind: TrashEntry.Kind) -> String {
        switch kind {
        case .task: "checklist"
        case .note: "note.text"
        case .project: "folder"
        }
    }

    private static func count(_ number: Int, _ noun: String) -> String {
        "\(number) \(noun)\(number == 1 ? "" : "s")"
    }
}
