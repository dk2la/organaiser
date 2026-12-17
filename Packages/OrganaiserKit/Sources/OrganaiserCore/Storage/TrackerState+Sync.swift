extension TrackerState {
    /// Applies changes that another device made and the store has already saved.
    /// Returns the records this device has to save back: where merging kept or produced
    /// a value different from the remote one (see `repairTaskKeys()`).
    mutating func merge(remote changes: [TrackerChange]) -> [TrackerRecord] {
        var writeBack: [TrackerRecordID: TrackerRecord] = [:]
        for change in changes {
            switch change {
            case .save(let record):
                if let kept = merge(remote: record) { writeBack[kept.id] = kept }
            case .delete(let id):
                remove(id)
            }
        }
        for record in repairTaskKeys() + addDefaultStatusesIfNone() { writeBack[record.id] = record }
        return writeBack.values.sorted { ($0.id.kind.rawValue, $0.id.name) < ($1.id.kind.rawValue, $1.id.name) }
    }

    /// An organizer always has Statuses: a new one (or one whose data sync removed, e.g. after
    /// signing out of iCloud) starts with the defaults. Returns the added records.
    mutating func addDefaultStatusesIfNone() -> [TrackerRecord] {
        guard statuses.isEmpty else { return [] }
        for status in Status.defaults { statuses[status.id] = status }
        return Status.defaults.map { .status($0) }
    }

    /// Restores the Task key rules after data from two devices met:
    /// - a counter is never below the highest number handed out for its prefix;
    /// - two Tasks with the same key (both devices created one offline) keep the key on the
    ///   earlier Task; the later one gets the next free number.
    /// The rule is deterministic, so both devices renumber the same Task the same way.
    /// Returns the changed records.
    mutating func repairTaskKeys() -> [TrackerRecord] {
        var changed: [TrackerRecordID: TrackerRecord] = [:]
        let highest = Dictionary(tasks.values.map { ($0.key.prefix, $0.key.number) }, uniquingKeysWith: max)
        for (prefix, number) in highest where (taskKeyCounters[prefix]?.lastNumber ?? 0) < number {
            let counter = TaskKeyCounter(prefix: prefix, lastNumber: number)
            taskKeyCounters[prefix] = counter
            changed[TrackerRecord.taskKeyCounter(counter).id] = .taskKeyCounter(counter)
        }

        let sameKey = Dictionary(grouping: tasks.values, by: \.key).values.filter { $0.count > 1 }
        for group in sameKey.sorted(by: { $0[0].key.description < $1[0].key.description }) {
            let later = group.sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }.dropFirst()
            for var task in later {
                task.key = nextTaskKey(prefix: task.key.prefix)
                tasks[task.id] = task
                changed[TrackerRecord.task(task).id] = .task(task)
                // swiftlint:disable:next force_unwrapping
                let counter = taskKeyCounters[task.key.prefix]!
                changed[TrackerRecord.taskKeyCounter(counter).id] = .taskKeyCounter(counter)
            }
        }
        return Array(changed.values)
    }

    /// Stores a remote record; returns the local record instead when the local one must win.
    private mutating func merge(remote record: TrackerRecord) -> TrackerRecord? {
        switch record {
        case .status(let status):
            statuses[status.id] = status
        case .task(let task):
            tasks[task.id] = task
        case .project(let project):
            projects[project.id] = project
        case .note(let note):
            notes[note.id] = note
        case .taskKeyCounter(let counter):
            // Counters only go up: a stale counter from another device must not hand out a number twice.
            if let local = taskKeyCounters[counter.prefix], local.lastNumber > counter.lastNumber {
                return .taskKeyCounter(local)
            }
            taskKeyCounters[counter.prefix] = counter
        case .activityEntry(let entry):
            activityLog.removeAll { $0.id == entry.id }
            activityLog.append(entry)
            activityLog.sort { $0.time < $1.time }
        }
        return nil
    }

    private mutating func remove(_ id: TrackerRecordID) {
        switch id.kind {
        case .status: statuses = statuses.filter { $0.key.uuidString != id.name }
        case .task: tasks = tasks.filter { $0.key.uuidString != id.name }
        case .project: projects = projects.filter { $0.key.uuidString != id.name }
        case .note: notes = notes.filter { $0.key.uuidString != id.name }
        case .taskKeyCounter: taskKeyCounters[id.name] = nil
        case .activityEntry: activityLog.removeAll { $0.id.uuidString == id.name }
        }
    }
}
