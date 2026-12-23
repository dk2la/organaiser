/// One stored Tracker record. This is the unit the storage boundary saves and syncs
/// (one CloudKit record each). Add a case when a new kind of Tracker data is stored.
public enum TrackerRecord: Hashable, Codable, Sendable {
    case status(Status)
    case task(Task)
    case project(Project)
    case note(Note)
    case label(TaskLabel)
    case taskKeyCounter(TaskKeyCounter)
    case activityEntry(ActivityEntry)
    /// A Capture or a Task generation from a Note, with its Proposals (synced like the rest; its queued
    /// audio stays on the recording device).
    case capture(Capture)

    public var id: TrackerRecordID {
        switch self {
        case .status(let status): TrackerRecordID(kind: .status, name: status.id.uuidString)
        case .task(let task): TrackerRecordID(kind: .task, name: task.id.uuidString)
        case .project(let project): TrackerRecordID(kind: .project, name: project.id.uuidString)
        case .note(let note): TrackerRecordID(kind: .note, name: note.id.uuidString)
        case .label(let label): TrackerRecordID(kind: .label, name: label.id.uuidString)
        case .taskKeyCounter(let counter): TrackerRecordID(kind: .taskKeyCounter, name: counter.prefix)
        case .activityEntry(let entry): TrackerRecordID(kind: .activityEntry, name: entry.id.uuidString)
        case .capture(let capture): TrackerRecordID(kind: .capture, name: capture.id.uuidString)
        }
    }
}

extension TrackerRecord {
    var status: Status? { if case .status(let value) = self { value } else { nil } }
    var task: Task? { if case .task(let value) = self { value } else { nil } }
    var project: Project? { if case .project(let value) = self { value } else { nil } }
    var note: Note? { if case .note(let value) = self { value } else { nil } }
    var label: TaskLabel? { if case .label(let value) = self { value } else { nil } }
    var taskKeyCounter: TaskKeyCounter? { if case .taskKeyCounter(let value) = self { value } else { nil } }
    var capture: Capture? { if case .capture(let value) = self { value } else { nil } }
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
        case taskKeyCounter
        case activityEntry
        case capture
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
