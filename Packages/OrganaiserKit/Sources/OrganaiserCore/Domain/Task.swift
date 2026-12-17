import Foundation

/// Something the user has to do. Lives in the Tracker and has a Status.
///
/// Note: inside this package and in files that import it, `Task` means this type.
/// Write `_Concurrency.Task` for a Swift concurrency task (or use `.task {}` in SwiftUI).
///
/// Fields added after the first release are optional, so records written by an older
/// version (and the CloudKit schema) stay compatible.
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
    /// Free-form context for the Task; nil when there is none.
    public var description: String?
    /// How much the Task matters; nil = no priority.
    public var priority: Priority?
    /// The day by which the Task must be done; nil = no Deadline.
    public var deadline: Day?
    /// Links to the Events made by scheduling the Task, oldest first; nil = never scheduled.
    public var eventLinks: [EventLink]?

    public init(
        id: UUID,
        key: TaskKey,
        title: String,
        statusID: Status.ID,
        createdAt: Date,
        doneAt: Date? = nil,
        projectID: Project.ID? = nil,
        description: String? = nil,
        priority: Priority? = nil,
        deadline: Day? = nil,
        eventLinks: [EventLink]? = nil
    ) {
        self.id = id
        self.key = key
        self.title = title
        self.statusID = statusID
        self.createdAt = createdAt
        self.doneAt = doneAt
        self.projectID = projectID
        self.description = description
        self.priority = priority
        self.deadline = deadline
        self.eventLinks = eventLinks
    }
}
