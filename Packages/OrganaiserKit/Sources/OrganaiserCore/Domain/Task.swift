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
    /// When the Task was completed; nil while its Status is not in the category Completed.
    public var doneAt: Date?
    /// When the Task was canceled; nil while its Status is not in the category Canceled.
    public var canceledAt: Date?
    /// The Project the Task belongs to; nil for an untriaged Task (key prefix `T`).
    public var projectID: Project.ID?
    /// Free-form context for the Task; nil when there is none.
    public var description: String?
    /// How much the Task matters; nil = no priority.
    public var priority: Priority?
    /// The day by which the Task must be done; nil = no Deadline.
    public var deadline: Day?
    /// The day the user intends to work on the Task; nil = not planned.
    public var plannedDate: Day?
    /// The ids of the Task's labels, set with `setLabels`; nil when it has none. An id can stand for a label that is
    /// not here (deleted, or not synced yet): read them with `TrackerState.labels(of:)`.
    public var labelIDs: [TaskLabel.ID]?
    /// The ids of the Task's epic and of its milestone in it; nil when it has none. They can stand for ones that are
    /// not here or do not fit together: read them with `TrackerState.epic(of:)` and `milestone(of:)`.
    public var epicID: Epic.ID?
    public var milestoneID: Milestone.ID?
    /// The points of the Task's Estimate; nil when it has none. The Task can be in a Project that does not use
    /// estimates: read it with `TrackerState.estimate(of:)`, and add Tasks up with `amount(of:)`.
    public var estimate: Int?
    /// The id of the sprint the Task was put in; nil when it was put in none. It can have gone on to a later one since,
    /// and the Project may not use sprints: read it with `SprintIndex.sprint(of:)`.
    public var sprintID: Sprint.ID?
    /// The Task's earlier keys, oldest first; each still finds the Task. nil while it never had another key.
    public var aliases: [TaskKey]?
    /// The Task's Checklist items in order; nil when it has none (see `checklistItems`).
    public var checklist: [ChecklistItem]?
    /// Links to the Events made by scheduling the Task, oldest first; nil = never scheduled.
    public var eventLinks: [EventLink]?
    /// When the Task was moved to Trash; nil while it is not in Trash.
    public var deletedAt: Date?
    /// true when the Task went to Trash because its Project was deleted, so restoring the Project brings it back.
    public var deletedWithProject: Bool?
    /// The Note the Task was generated from; nil when it comes from no Note.
    public var noteID: Note.ID?
    /// The Task's place in the user's own order; nil until it is moved: then its place follows from when it was
    /// created (see `ManualOrder`).
    public var manualOrder: String?
    /// The name of the Agent the Task is for; nil when it is for none.
    public var agent: String?
    /// The Task this one is a subtask of; nil when it is of none. The parent can be in Trash or not here (deleted, or
    /// not synced yet): read it with `TrackerState.parent(of:)`.
    public var parentID: Task.ID?
    /// The Task whose deletion took this one to Trash with it, so restoring that one brings this one back.
    public var deletedWithTask: Task.ID?

    public init(
        id: UUID,
        key: TaskKey,
        title: String,
        statusID: Status.ID,
        createdAt: Date,
        doneAt: Date? = nil,
        canceledAt: Date? = nil,
        projectID: Project.ID? = nil,
        description: String? = nil,
        priority: Priority? = nil,
        deadline: Day? = nil,
        plannedDate: Day? = nil,
        labelIDs: [TaskLabel.ID]? = nil,
        aliases: [TaskKey]? = nil,
        checklist: [ChecklistItem]? = nil,
        eventLinks: [EventLink]? = nil,
        deletedAt: Date? = nil,
        deletedWithProject: Bool? = nil,
        noteID: Note.ID? = nil,
        manualOrder: String? = nil,
        agent: String? = nil,
        epicID: Epic.ID? = nil,
        milestoneID: Milestone.ID? = nil,
        estimate: Int? = nil,
        sprintID: Sprint.ID? = nil,
        parentID: Task.ID? = nil,
        deletedWithTask: Task.ID? = nil
    ) {
        self.id = id
        self.key = key
        self.title = title
        self.statusID = statusID
        self.createdAt = createdAt
        self.doneAt = doneAt
        self.canceledAt = canceledAt
        self.projectID = projectID
        self.description = description
        self.priority = priority
        self.deadline = deadline
        self.plannedDate = plannedDate
        self.labelIDs = labelIDs
        self.aliases = aliases
        self.checklist = checklist
        self.eventLinks = eventLinks
        self.deletedAt = deletedAt
        self.deletedWithProject = deletedWithProject
        self.noteID = noteID
        self.manualOrder = manualOrder
        self.agent = agent
        self.epicID = epicID
        self.milestoneID = milestoneID
        self.estimate = estimate
        self.sprintID = sprintID
        self.parentID = parentID
        self.deletedWithTask = deletedWithTask
    }

    /// Whether the Task is in Trash.
    public var isInTrash: Bool { deletedAt != nil }

    /// When the Task was completed or canceled; nil while it is open.
    public var closedAt: Date? { doneAt ?? canceledAt }

    /// Puts the Task in `status` at `time`: records when it was completed or canceled, or clears that.
    /// Between two Statuses of the same category the time stays.
    mutating func enter(_ status: Status, at time: Date) {
        statusID = status.id
        doneAt = status.category == .completed ? doneAt ?? time : nil
        canceledAt = status.category == .canceled ? canceledAt ?? time : nil
    }

    /// The current Task key followed by every alias.
    public var allKeys: [TaskKey] { [key] + (aliases ?? []) }

    /// Gives the Task `newKey` and keeps its current key as an alias.
    mutating func rekey(to newKey: TaskKey) {
        guard newKey != key else { return }
        if !(aliases ?? []).contains(key) { aliases = (aliases ?? []) + [key] }
        key = newKey
    }
}
