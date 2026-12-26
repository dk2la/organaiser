/// One stored Tracker record. This is the unit the storage boundary saves and syncs
/// (one CloudKit record each). Add a case when a new kind of Tracker data is stored.
/// Indirect, because records are kept and compared by the thousand and most are large: moving one moves a reference.
public indirect enum TrackerRecord: Hashable, Codable, Sendable {
    case status(Status)
    case task(Task)
    case project(Project)
    case note(Note)
    case label(TaskLabel)
    case epic(Epic)
    case milestone(Milestone)
    case sprintPlan(SprintPlan)
    case sprintResult(SprintResult)
    case comment(Comment)
    case relation(Relation)
    case gitHubLink(GitHubLink)
    case gitHubLinkRemoval(GitHubLinkRemoval)
    case gitHubIssue(GitHubIssueLink)
    case repository(ConnectedRepository)
    case statusRule(StatusRule)
    case taskKeyCounter(TaskKeyCounter)
    case activityEntry(ActivityEntry)
    /// A Capture or what was found in a Note, with its Proposals (synced like the rest; its queued
    /// audio stays on the recording device).
    case capture(Capture)
    case connectedAgent(ConnectedAgent)
    case savedView(SavedView)
    case taskDraft(TaskDraft)

    public var id: TrackerRecordID {
        switch self {
        case .status(let status): TrackerRecordID(kind: .status, name: status.id.uuidString)
        case .task(let task): TrackerRecordID(kind: .task, name: task.id.uuidString)
        case .project(let project): TrackerRecordID(kind: .project, name: project.id.uuidString)
        case .note(let note): TrackerRecordID(kind: .note, name: note.id.uuidString)
        case .label(let label): TrackerRecordID(kind: .label, name: label.id.uuidString)
        case .epic(let epic): TrackerRecordID(kind: .epic, name: epic.id.uuidString)
        case .milestone(let milestone): TrackerRecordID(kind: .milestone, name: milestone.id.uuidString)
        case .sprintPlan(let plan): TrackerRecordID(kind: .sprintPlan, name: plan.id.uuidString)
        case .sprintResult(let result): TrackerRecordID(kind: .sprintResult, name: result.id.uuidString)
        case .comment(let comment): TrackerRecordID(kind: .comment, name: comment.id.uuidString)
        case .relation(let relation): TrackerRecordID(kind: .relation, name: relation.id.uuidString)
        case .gitHubLink(let link): TrackerRecordID(kind: .gitHubLink, name: link.id.uuidString)
        case .gitHubLinkRemoval(let removal): TrackerRecordID(kind: .gitHubLinkRemoval, name: removal.id.uuidString)
        case .gitHubIssue(let issue): TrackerRecordID(kind: .gitHubIssue, name: issue.id.uuidString)
        case .repository(let repository): TrackerRecordID(kind: .repository, name: repository.id.uuidString)
        case .statusRule(let rule): TrackerRecordID(kind: .statusRule, name: rule.id.uuidString)
        case .taskKeyCounter(let counter): TrackerRecordID(kind: .taskKeyCounter, name: counter.prefix)
        case .activityEntry(let entry): TrackerRecordID(kind: .activityEntry, name: entry.id.uuidString)
        case .capture(let capture): TrackerRecordID(kind: .capture, name: capture.id.uuidString)
        case .connectedAgent(let agent): TrackerRecordID(kind: .connectedAgent, name: agent.id.uuidString)
        case .savedView(let view): TrackerRecordID(kind: .savedView, name: view.id.uuidString)
        case .taskDraft(let draft): TrackerRecordID(kind: .taskDraft, name: draft.id.uuidString)
        }
    }
}

extension TrackerRecord {
    var status: Status? { if case .status(let value) = self { value } else { nil } }
    var task: Task? { if case .task(let value) = self { value } else { nil } }
    var project: Project? { if case .project(let value) = self { value } else { nil } }
    var note: Note? { if case .note(let value) = self { value } else { nil } }
    var label: TaskLabel? { if case .label(let value) = self { value } else { nil } }
    var epic: Epic? { if case .epic(let value) = self { value } else { nil } }
    var milestone: Milestone? { if case .milestone(let value) = self { value } else { nil } }
    var sprintPlan: SprintPlan? { if case .sprintPlan(let value) = self { value } else { nil } }
    var sprintResult: SprintResult? { if case .sprintResult(let value) = self { value } else { nil } }
    var comment: Comment? { if case .comment(let value) = self { value } else { nil } }
    var relation: Relation? { if case .relation(let value) = self { value } else { nil } }
    var gitHubLink: GitHubLink? { if case .gitHubLink(let value) = self { value } else { nil } }
    var gitHubLinkRemoval: GitHubLinkRemoval? { if case .gitHubLinkRemoval(let value) = self { value } else { nil } }
    var gitHubIssue: GitHubIssueLink? { if case .gitHubIssue(let value) = self { value } else { nil } }
    var repository: ConnectedRepository? { if case .repository(let value) = self { value } else { nil } }
    var statusRule: StatusRule? { if case .statusRule(let value) = self { value } else { nil } }
    var taskKeyCounter: TaskKeyCounter? { if case .taskKeyCounter(let value) = self { value } else { nil } }
    var savedView: SavedView? { if case .savedView(let value) = self { value } else { nil } }
    var taskDraft: TaskDraft? { if case .taskDraft(let value) = self { value } else { nil } }
    var capture: Capture? { if case .capture(let value) = self { value } else { nil } }
}

extension TrackerRecord {
    /// The Task that a record belongs to, when it is about one and only refers to it.
    var ownerTaskID: Task.ID? {
        comment?.taskID ?? gitHubLink?.taskID ?? gitHubLinkRemoval?.taskID ?? gitHubIssue?.taskID
    }

    /// The Tasks a record is about and only refers to: one, or both of a Relation.
    var taskIDs: [Task.ID] {
        relation.map { [$0.taskID, $0.otherTaskID] } ?? ownerTaskID.map { [$0] } ?? []
    }
}

/// Identifies a stored record: its kind plus a name unique within that kind
/// (a UUID string, or the prefix for a Task key counter).
public struct TrackerRecordID: Hashable, Codable, Sendable {
    public enum Kind: String, Hashable, Codable, Sendable, CaseIterable {
        case status
        case task
        case project
        case note
        case label
        case epic
        case milestone
        case sprintPlan
        case sprintResult
        case comment
        case relation
        case gitHubLink
        case gitHubLinkRemoval
        case gitHubIssue
        case repository
        case statusRule
        case taskKeyCounter
        case activityEntry
        case capture
        case connectedAgent
        case savedView
        case taskDraft
    }

    public var kind: Kind
    public var name: String

    public init(kind: Kind, name: String) {
        self.kind = kind
        self.name = name
    }
}

/// A change the command layer asks the store to persist.
public enum TrackerChange: Hashable, Sendable {
    case save(TrackerRecord)
    /// Saves a record the device added by itself, not an Actor, such as a default Status or a record
    /// imported from the local file. It never replaces a stored record, and a syncing store never lets it
    /// overwrite the server's (see `ProvisionalRecords`).
    case saveProvisional(TrackerRecord)
    case delete(TrackerRecordID)
}
