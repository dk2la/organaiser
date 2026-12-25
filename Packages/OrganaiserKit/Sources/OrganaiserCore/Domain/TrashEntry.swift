import Foundation

/// One item in Trash, as the Trash screen lists it: a Task, a Note or a Project.
/// What went to Trash with it is not listed on its own, but comes back with it: the Tasks and Notes of a Project, the
/// subtasks of a Task.
public struct TrashEntry: Identifiable, Hashable, Codable, Sendable {
    /// What kind of item is in Trash.
    public enum Kind: String, Hashable, Codable, Sendable, CaseIterable {
        case task
        case note
        case project

        /// The kind as a user reads it: "Task", "Note", "Project".
        public var name: String {
            switch self {
            case .task: "Task"
            case .note: "Note"
            case .project: "Project"
            }
        }
    }

    /// The item's id: pass it to `restore_from_trash` or `delete_from_trash`.
    public var id: UUID
    public var kind: Kind
    /// The Task's or Note's title, or the Project's name.
    public var title: String
    /// The Task key (e.g. ORG-3) or the Project key (e.g. ORG); nil for a Note.
    public var key: String?
    /// The Project key of the Project a Task or Note belongs to; nil for a Project or an item without one.
    public var projectKey: String?
    /// When the item was moved to Trash.
    public var deletedAt: Date
    /// How many Tasks are in Trash with it and come back with it: those of a Project, or the subtasks of a Task at
    /// every depth. 0 for a Note.
    public var taskCount: Int
    /// For a Project: how many of its Notes are in Trash with it (they come back with it). 0 otherwise.
    public var noteCount: Int

    public init(
        id: UUID, kind: Kind, title: String, key: String? = nil, projectKey: String? = nil, deletedAt: Date,
        taskCount: Int = 0, noteCount: Int = 0
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.key = key
        self.projectKey = projectKey
        self.deletedAt = deletedAt
        self.taskCount = taskCount
        self.noteCount = noteCount
    }

    /// e.g. `Task T-1 “Buy milk”`, `Project ORG “Organaiser”`, `Note “Ideas”`.
    public var readableName: String {
        [kind.name, key, "“\(title)”"].compactMap { $0 }.joined(separator: " ")
    }
}
