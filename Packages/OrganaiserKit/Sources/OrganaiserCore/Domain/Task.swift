import Foundation

/// Something the user has to do. Lives in the Tracker and has a Status.
///
/// Note: inside this package and in files that import it, `Task` means this type.
/// Write `_Concurrency.Task` for a Swift concurrency task (or use `.task {}` in SwiftUI).
///
/// Fields added after the first release are optional, so records written by an older
/// version (and the CloudKit schema) stay compatible.
///
/// It has many fields and there are thousands of Tasks, so a Task is a reference to fields that never change: a copy
/// costs next to nothing, and a change makes new ones.
public struct Task: Identifiable, Hashable, Codable, Sendable {
    private var box: Box
    /// To change some of them.
    private var fields: StoredTask {
        get { box.fields }
        set { box = Box(newValue) }
    }

    public var id: UUID { box.fields.id }
    public var key: TaskKey {
        get { box.fields.key }
        set { fields.key = newValue }
    }
    public var title: String {
        get { box.fields.title }
        set { fields.title = newValue }
    }
    public var statusID: Status.ID {
        get { box.fields.statusID }
        set { fields.statusID = newValue }
    }
    public var createdAt: Date {
        get { box.fields.createdAt }
        set { fields.createdAt = newValue }
    }
    /// When the Task was completed; nil while its Status is not in the category Completed.
    public var doneAt: Date? {
        get { box.fields.doneAt }
        set { fields.doneAt = newValue }
    }
    /// When the Task was canceled; nil while its Status is not in the category Canceled.
    public var canceledAt: Date? {
        get { box.fields.canceledAt }
        set { fields.canceledAt = newValue }
    }
    /// The Project the Task belongs to; nil for an untriaged Task (key prefix `T`).
    public var projectID: Project.ID? {
        get { box.fields.projectID }
        set { fields.projectID = newValue }
    }
    /// Free-form context for the Task; nil when there is none.
    public var description: String? {
        get { box.fields.description }
        set { fields.description = newValue }
    }
    /// How much the Task matters; nil = no priority.
    public var priority: Priority? {
        get { box.fields.priority }
        set { fields.priority = newValue }
    }
    /// The day by which the Task must be done; nil = no Deadline.
    public var deadline: Day? {
        get { box.fields.deadline }
        set { fields.deadline = newValue }
    }
    /// The day the user intends to work on the Task; nil = not planned.
    public var plannedDate: Day? {
        get { box.fields.plannedDate }
        set { fields.plannedDate = newValue }
    }
    /// The ids of the Task's labels, set with `setLabels`; nil when it has none. An id can stand for a label that is
    /// not here (deleted, or not synced yet): read them with `TrackerState.labels(of:)`.
    public var labelIDs: [TaskLabel.ID]? {
        get { box.fields.labelIDs }
        set { fields.labelIDs = newValue }
    }
    /// The ids of the Task's epic and of its milestone in it; nil when it has none. They can stand for ones that are
    /// not here or do not fit together: read them with `TrackerState.epic(of:)` and `milestone(of:)`.
    public var epicID: Epic.ID? {
        get { box.fields.epicID }
        set { fields.epicID = newValue }
    }
    public var milestoneID: Milestone.ID? {
        get { box.fields.milestoneID }
        set { fields.milestoneID = newValue }
    }
    /// The points of the Task's Estimate; nil when it has none. The Task can be in a Project that does not use
    /// estimates: read it with `TrackerState.estimate(of:)`, and add Tasks up with `amount(of:)`.
    public var estimate: Int? {
        get { box.fields.estimate }
        set { fields.estimate = newValue }
    }
    /// The id of the sprint the Task was put in; nil when it was put in none. It can have gone on to a later one since,
    /// and the Project may not use sprints: read it with `SprintIndex.sprint(of:)`.
    public var sprintID: Sprint.ID? {
        get { box.fields.sprintID }
        set { fields.sprintID = newValue }
    }
    /// The Task's earlier keys, oldest first; each still finds the Task. nil while it never had another key.
    public var aliases: [TaskKey]? {
        get { box.fields.aliases }
        set { fields.aliases = newValue }
    }
    /// The Task's Checklist items in order; nil when it has none (see `checklistItems`).
    public var checklist: [ChecklistItem]? {
        get { box.fields.checklist }
        set { fields.checklist = newValue }
    }
    /// Links to the Events made by scheduling the Task, oldest first; nil = never scheduled.
    public var eventLinks: [EventLink]? {
        get { box.fields.eventLinks }
        set { fields.eventLinks = newValue }
    }
    /// When the Task was moved to Trash; nil while it is not in Trash.
    public var deletedAt: Date? {
        get { box.fields.deletedAt }
        set { fields.deletedAt = newValue }
    }
    /// true when the Task went to Trash because its Project was deleted, so restoring the Project brings it back.
    public var deletedWithProject: Bool? {
        get { box.fields.deletedWithProject }
        set { fields.deletedWithProject = newValue }
    }
    /// The Note the Task was generated from; nil when it comes from no Note.
    public var noteID: Note.ID? {
        get { box.fields.noteID }
        set { fields.noteID = newValue }
    }
    /// The Task's place in the user's own order; nil until it is moved: then its place follows from when it was
    /// created (see `ManualOrder`).
    public var manualOrder: String? {
        get { box.fields.manualOrder }
        set { fields.manualOrder = newValue }
    }
    /// The name of the Agent the Task is for; nil when it is for none.
    public var agent: String? {
        get { box.fields.agent }
        set { fields.agent = newValue }
    }
    /// The Task this one is a subtask of; nil when it is of none. The parent can be in Trash or not here (deleted, or
    /// not synced yet): read it with `TrackerState.parent(of:)`.
    public var parentID: Task.ID? {
        get { box.fields.parentID }
        set { fields.parentID = newValue }
    }
    /// The Task whose deletion took this one to Trash with it, so restoring that one brings this one back.
    public var deletedWithTask: Task.ID? {
        get { box.fields.deletedWithTask }
        set { fields.deletedWithTask = newValue }
    }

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
        box = Box(StoredTask(
            id: id, key: key, title: title, statusID: statusID, createdAt: createdAt, doneAt: doneAt,
            canceledAt: canceledAt, projectID: projectID, description: description, priority: priority,
            deadline: deadline, plannedDate: plannedDate, labelIDs: labelIDs, epicID: epicID, milestoneID:
            milestoneID, estimate: estimate, sprintID: sprintID, aliases: aliases, checklist: checklist,
            eventLinks: eventLinks, deletedAt: deletedAt, deletedWithProject: deletedWithProject, noteID:
            noteID, manualOrder: manualOrder, agent: agent, parentID: parentID, deletedWithTask:
            deletedWithTask))
    }

    init(_ fields: StoredTask) { box = Box(fields) }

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

extension Task {
    public init(from decoder: any Decoder) throws {
        self.init(try StoredTask(from: decoder))
    }

    public func encode(to encoder: any Encoder) throws {
        try box.fields.encode(to: encoder)
    }

    public static func == (lhs: Task, rhs: Task) -> Bool {
        lhs.box === rhs.box || lhs.box.fields == rhs.box.fields
    }

    public func hash(into hasher: inout Hasher) { hasher.combine(box.fields) }
}

/// The fields of a Task and all copies of it. Nothing ever sets them, which the compiler cannot check here: reading one
/// field of a constant first copies all of them in a debug build.
private final class Box: @unchecked Sendable {
    @exclusivity(unchecked) var fields: StoredTask

    init(_ fields: StoredTask) { self.fields = fields }
}
