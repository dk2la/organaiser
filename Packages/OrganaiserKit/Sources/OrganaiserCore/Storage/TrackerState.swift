/// All Tracker data in memory, as commands read and change it.
///
/// Commands mutate a copy; the command layer diffs it against the original to find
/// what changed, persists that and records it in the Activity log. A command therefore
/// cannot forget to log or to save.
public struct TrackerState: Sendable, Equatable {
    public internal(set) var statuses: [Status.ID: Status] = [:]
    public internal(set) var tasks: [Task.ID: Task] = [:]
    public internal(set) var taskKeyCounters: [String: TaskKeyCounter] = [:]
    /// The Activity log, oldest first. Kept out of the diff: the command layer appends to it.
    public internal(set) var activityLog: [ActivityEntry] = []

    init(records: [TrackerRecord]) {
        for record in records {
            switch record {
            case .status(let status): statuses[status.id] = status
            case .task(let task): tasks[task.id] = task
            case .taskKeyCounter(let counter): taskKeyCounters[counter.prefix] = counter
            case .activityEntry(let entry): activityLog.append(entry)
            }
        }
        activityLog.sort { $0.time < $1.time }
    }

    /// Statuses in board order.
    public var orderedStatuses: [Status] {
        statuses.values.sorted { ($0.position, $0.name) < ($1.position, $1.name) }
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
        for counter in taskKeyCounters.values { insert(.taskKeyCounter(counter), into: &result) }
        return result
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
