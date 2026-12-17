import Foundation

/// Something the user has to do. Lives in the Tracker and has a Status.
///
/// Note: inside this package and in files that import it, `Task` means this type.
/// Write `_Concurrency.Task` for a Swift concurrency task (or use `.task {}` in SwiftUI).
public struct Task: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var key: TaskKey
    public var title: String
    public var statusID: Status.ID
    public var createdAt: Date
    /// When the Task entered the Done-role Status; nil while it is in any other Status.
    public var doneAt: Date?
    /// The Project the Task belongs to; nil for an untriaged Task (key prefix `T`).
    public var projectID: Project.ID?

    public init(
        id: UUID, key: TaskKey, title: String, statusID: Status.ID, createdAt: Date,
        doneAt: Date? = nil, projectID: Project.ID? = nil
    ) {
        self.id = id
        self.key = key
        self.title = title
        self.statusID = statusID
        self.createdAt = createdAt
        self.doneAt = doneAt
        self.projectID = projectID
    }
}
