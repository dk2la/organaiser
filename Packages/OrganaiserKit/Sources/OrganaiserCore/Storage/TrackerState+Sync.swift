extension TrackerState {
    /// Applies changes that another device made and the store has already saved.
    /// Returns what this device has to save back: where merging kept or produced
    /// a value different from the remote one (see `repairTaskKeys()`), and the default Statuses.
    mutating func merge(remote: RemoteChanges) -> [TrackerChange] {
        var writeBack: [TrackerRecordID: TrackerRecord] = [:]
        for change in remote.changes {
            switch change {
            case .save(let record), .saveProvisional(let record):
                if let kept = merge(remote: record) { writeBack[kept.id] = kept }
            case .delete(let id):
                remove(id)
            }
        }
        let defaults = addDefaultStatusesIfNone()
        var repaired = raiseTaskKeyCounters()
        // While more changes follow, a free key may turn out to be taken by a record that is not here yet.
        if remote.isComplete || remote.changes.isEmpty { repaired += repairProjectKeys() + repairTaskKeys() }
        if remote.isComplete { repaired += moveTasksWithoutStatusToBacklog() }
        for record in repaired { writeBack[record.id] = record }
        let saves = writeBack.values.sorted { ($0.id.kind.rawValue, $0.id.name) < ($1.id.kind.rawValue, $1.id.name) }
        return defaults.map { .saveProvisional($0) } + saves.map { .save($0) }
    }

    /// An organizer always has Statuses: a new one (or one whose data sync removed, e.g. after
    /// signing out of iCloud) starts with the defaults. Returns the added records. They are provisional:
    /// the user may have changed or deleted them on another device.
    mutating func addDefaultStatusesIfNone() -> [TrackerRecord] {
        guard statuses.isEmpty else { return [] }
        for status in Status.defaults { statuses[status.id] = status }
        return Status.defaults.map { .status($0) }
    }

    /// Tasks whose Status another device deleted (or that were in a default Status this device dropped)
    /// move to Backlog, as `DeleteStatus` does. Only once everything has arrived: before that the Status
    /// may just not be here yet. Returns the changed records.
    mutating func moveTasksWithoutStatusToBacklog() -> [TrackerRecord] {
        guard let backlog else { return [] }
        var changed: [TrackerRecord] = []
        for var task in tasks.values where statuses[task.statusID] == nil {
            task.statusID = backlog.id
            task.doneAt = nil
            tasks[task.id] = task
            changed.append(.task(task))
        }
        return changed
    }

    /// Two Projects with the same Project key (both devices created one offline): the earlier Project
    /// (createdAt, then id) keeps the key, the later one gets the first free key made by adding a letter
    /// (ORG becomes ORGA), and its Tasks follow with their old keys kept as aliases. The rule is
    /// deterministic, so both devices make the same repair. Returns the changed records.
    mutating func repairProjectKeys() -> [TrackerRecord] {
        let before = self
        let sameKey = Dictionary(grouping: projects.values, by: \.key).values.filter { $0.count > 1 }
        for group in sameKey.sorted(by: { $0[0].key < $1[0].key }) {
            let later = group.sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }.dropFirst()
            for project in later {
                _ = changeKey(of: project, to: freeProjectKey(like: project.key))
            }
        }
        return changes(since: before).compactMap(\.after)
    }

    /// The first Project key made from `key` by adding (or, at the maximum length, replacing) a last letter
    /// that no Project uses and whose Task key counter was never used.
    private func freeProjectKey(like key: String) -> String {
        let stem = key.count < Project.keyLength.upperBound ? key : String(key.dropLast())
        let candidates = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map { stem + String($0) }
        return candidates.first { candidate in
            project(withKey: candidate) == nil && (taskKeyCounters[candidate]?.lastNumber ?? 0) == 0
        } ?? candidates.first { project(withKey: $0) == nil } ?? key
    }

    /// A counter is never below the highest number handed out for its prefix, also when Tasks arrived
    /// without it. Returns the changed records.
    mutating func raiseTaskKeyCounters() -> [TrackerRecord] {
        var changed: [TrackerRecord] = []
        let highest = Dictionary(tasks.values.map { ($0.key.prefix, $0.key.number) }, uniquingKeysWith: max)
        for (prefix, number) in highest where (taskKeyCounters[prefix]?.lastNumber ?? 0) < number {
            let counter = TaskKeyCounter(prefix: prefix, lastNumber: number)
            taskKeyCounters[prefix] = counter
            changed.append(.taskKeyCounter(counter))
        }
        return changed
    }

    /// Two Tasks with the same key (both devices created one offline) keep the key on the earlier Task;
    /// the later one gets the next free number and keeps the old key as an alias
    /// (it finds the later Task only when no other Task holds the key, see TaskReference.swift).
    /// The rule is deterministic, so both devices renumber the same Task the same way. The counters must
    /// be raised first. Returns the changed records.
    mutating func repairTaskKeys() -> [TrackerRecord] {
        var changed: [TrackerRecordID: TrackerRecord] = [:]
        let sameKey = Dictionary(grouping: tasks.values, by: \.key).values.filter { $0.count > 1 }
        for group in sameKey.sorted(by: { $0[0].key.description < $1[0].key.description }) {
            let later = group.sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }.dropFirst()
            for var task in later {
                task.rekey(to: nextTaskKey(prefix: task.key.prefix))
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
        case .capture(let capture):
            captures[capture.id] = capture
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
        case .capture: captures = captures.filter { $0.key.uuidString != id.name }
        }
    }
}
