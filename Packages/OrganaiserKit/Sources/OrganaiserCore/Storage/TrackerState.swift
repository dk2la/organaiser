import Foundation

/// All Tracker data in memory, as commands read and change it.
///
/// Commands mutate a copy; the command layer diffs it against the original to find
/// what changed, persists that and records it in the Activity log. A command therefore
/// cannot forget to log or to save.
public struct TrackerState: Sendable, Equatable {
    public internal(set) var statuses: [Status.ID: Status] = [:]
    public internal(set) var tasks: [Task.ID: Task] = [:]
    public internal(set) var projects: [Project.ID: Project] = [:]
    public internal(set) var notes: [Note.ID: Note] = [:]
    public internal(set) var taskKeyCounters: [String: TaskKeyCounter] = [:]
    /// Captures and Task generations from Notes, with their Proposals.
    public internal(set) var captures: [Capture.ID: Capture] = [:]
    /// The Activity log, oldest first. Kept out of the diff: the command layer appends to it.
    public internal(set) var activityLog: [ActivityEntry] = []

    init(records: [TrackerRecord]) {
        for record in records {
            switch record {
            case .status(let status): statuses[status.id] = status
            case .task(let task): tasks[task.id] = task
            case .project(let project): projects[project.id] = project
            case .note(let note): notes[note.id] = note
            case .taskKeyCounter(let counter): taskKeyCounters[counter.prefix] = counter
            case .activityEntry(let entry): activityLog.append(entry)
            case .capture(let capture): captures[capture.id] = capture
            }
        }
        activityLog.sort { $0.time < $1.time }
    }

    /// Statuses in board order. Backlog is first and Done last, also when sync brought together
    /// positions from two devices.
    public var orderedStatuses: [Status] {
        func rank(_ status: Status) -> Int {
            switch status.role {
            case .backlog: 0
            case nil: 1
            case .done: 2
            }
        }
        return statuses.values.sorted {
            (rank($0), $0.position, $0.name, $0.id.uuidString) < (rank($1), $1.position, $1.name, $1.id.uuidString)
        }
    }

    /// Projects not in Trash, sorted by name, then key.
    public var orderedProjects: [Project] {
        projects.values.filter { !$0.isInTrash }.sorted {
            ($0.name.localizedLowercase, $0.key) < ($1.name.localizedLowercase, $1.key)
        }
    }

    /// The Project with this Project key, compared case-insensitively, also when it is in Trash
    /// (a Project in Trash keeps its key).
    public func project(withKey key: String) -> Project? {
        let wanted = key.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return projects.values.first { $0.key.uppercased() == wanted }
    }

    /// The Status with the Backlog role.
    public var backlog: Status? {
        statuses.values.first { $0.role == .backlog }
    }

    /// Every record except Activity log entries, keyed by ID: what commands change and undo restores.
    var undoableRecords: [TrackerRecordID: TrackerRecord] {
        var result: [TrackerRecordID: TrackerRecord] = [:]
        for status in statuses.values { insert(.status(status), into: &result) }
        for task in tasks.values { insert(.task(task), into: &result) }
        for project in projects.values { insert(.project(project), into: &result) }
        for note in notes.values { insert(.note(note), into: &result) }
        for counter in taskKeyCounters.values { insert(.taskKeyCounter(counter), into: &result) }
        for capture in captures.values { insert(.capture(capture), into: &result) }
        return result
    }

    /// Puts `record` in place of the record with `id`, or removes that record when `record` is nil.
    /// Activity log entries are not handled here: only the command layer appends to the log.
    mutating func setRecord(_ record: TrackerRecord?, for id: TrackerRecordID) {
        switch id.kind {
        case .status: Self.set(&statuses, name: id.name, to: record?.status)
        case .task: Self.set(&tasks, name: id.name, to: record?.task)
        case .project: Self.set(&projects, name: id.name, to: record?.project)
        case .note: Self.set(&notes, name: id.name, to: record?.note)
        case .taskKeyCounter: taskKeyCounters[id.name] = record?.taskKeyCounter
        case .capture: Self.set(&captures, name: id.name, to: record?.capture)
        case .activityEntry: break
        }
    }

    private static func set<Value>(_ values: inout [UUID: Value], name: String, to value: Value?) {
        guard let key = UUID(uuidString: name) else { return }
        values[key] = value
    }

    private func insert(_ record: TrackerRecord, into records: inout [TrackerRecordID: TrackerRecord]) {
        records[record.id] = record
    }

    /// The record changes that turn `old` into `self` (Activity log excluded).
    func changes(since old: TrackerState) -> [RecordChange] {
        let before = old.undoableRecords
        let after = undoableRecords
        return Set(before.keys).union(after.keys)
            .filter { before[$0] != after[$0] }
            .sorted { ($0.kind.rawValue, $0.name) < ($1.kind.rawValue, $1.name) }
            .map { RecordChange(before: before[$0], after: after[$0]) }
    }
}
