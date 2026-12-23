import CloudKit
import OrganaiserCore

/// Fetching everything again after an update of the app.
///
/// A version of the app stores the records it fetches without the fields it does not know, and skips record
/// types it does not know. The engine never brings those records again. So the file remembers what the version
/// that wrote it knew (`knownFields`), and a version that knows more needs every record once more. Nobody has to
/// raise a number: both sides follow from `CloudKitRecordMapper.schema(for:)`. Only the fields of a record type
/// count, not what is inside a `json` field.
///
/// Until all records are here (they arrive in one step, so an interrupted refetch starts over):
/// - nothing is uploaded: it could replace fuller records;
/// - the command layer is told that data is missing, so what it derives from the stored records is not saved;
/// - changes made here are remembered with the record before them (`edits`), to tell the values the user
///   changed from those that were only missing.
extension SyncFile {
    /// What a file knows that does not say so: the fields from before the first ones added in Tracker 2.0.
    /// Never add to it.
    static let oldestFields = Set([
        "Status": ["id", "name", "position", "role"],
        "Task": [
            "id", "key", "title", "statusID", "createdAt", "doneAt", "projectID", "description", "priority",
            "deadline", "plannedDate", "aliases", "checklist", "eventLinks", "deletedAt", "deletedWithProject", "noteID"
        ],
        "Project": ["id", "name", "key", "createdAt", "deletedAt"],
        "Note": ["id", "title", "body", "projectID", "createdAt", "updatedAt", "deletedAt", "deletedWithProject"],
        "TaskKeyCounter": ["prefix", "lastNumber"],
        "ActivityEntry": ["id", "time", "actor", "commandName", "arguments", "changes", "eventChanges"],
        "Capture": ["id", "transcript", "createdAt", "status", "proposals", "rejectedCalls", "noteID"]
    ].flatMap { type, fields in fields.map { "\(type).\($0)" } })

    /// Whether records here may lack values the server has.
    var needsRefetch: Bool { !CloudKitRecordMapper.knownFields.isSubset(of: knownFields) }

    /// Whether nothing may be uploaded before everything the server has was fetched.
    var holdsUploads: Bool { needsRefetch || provisional.awaitsFetch }

    /// Whether this device knew once what the server has, so that the app may change data by a rule.
    var canRunAutomaticRules: Bool { !needsRefetch && !provisional.awaitsFirstFetch }

    /// The same for a device with this iCloud account. Without iCloud (no account, switched off for the app, or not
    /// allowed on this device) no fetch will ever come, so what is here is everything. While there may be an account
    /// (offline, not ready, or unknown) the rules wait, also after the user signed in later.
    func canRunAutomaticRules(account: CKAccountStatus) -> Bool {
        switch account {
        case .noAccount, .restricted: true
        case .available, .temporarilyUnavailable, .couldNotDetermine: canRunAutomaticRules
        @unknown default: canRunAutomaticRules
        }
    }

    /// Call before a change on this device.
    mutating func noteEdit(of id: TrackerRecordID) {
        if needsRefetch, edits[id] == nil { edits[id] = Edit(base: records[id]) }
    }

    /// `local`, which the user changed, with the values it was missing.
    mutating func complete(_ local: TrackerRecord, with server: TrackerRecord) throws -> TrackerRecord {
        guard needsRefetch else { return local }
        let base = edits[local.id]?.base ?? local
        edits[local.id] = Edit(base: server)
        return try CloudKitRecordMapper.merge(local, base: base, server: server, unlessKnown: knownFields)
    }

    /// What to tell the command layer about changes from the engine. While records lack fields it is every
    /// record: the command layer worked out the Statuses of Projects from them, and works them out anew.
    func changesToReport(_ changes: [TrackerChange]) -> [TrackerChange] {
        guard needsRefetch, !changes.isEmpty else { return changes }
        return changes.filter { if case .delete = $0 { true } else { false } } + records.values.map { .save($0) }
    }

    struct Refetched {
        var changes: [TrackerChange] = []
        var pending: [CKSyncEngine.PendingRecordZoneChange] = []
        /// Records only a newer version of the app can read.
        var skipped: [(recordID: CKRecord.ID, error: any Error)] = []
    }

    /// Takes in every record the server has.
    /// `queued`: names of the records with a change the engine has yet to send.
    mutating func finishRefetch(_ serverRecords: [CKRecord], queued: Set<String>) -> Refetched {
        guard needsRefetch else { return Refetched() }
        var outcome = Refetched()
        let before = Set(records.keys)
        let edited = Set(edits.keys.filter { !provisional.contains($0) })
        let waiting = queued.union(refused).union(edited.map { CloudKitRecordMapper.recordID(for: $0).recordName })
        // What the engine brought meanwhile is complete, and it brings what changes after that.
        for ckRecord in serverRecords where !delivered.contains(ckRecord.recordID.recordName) {
            let isWaiting = waiting.contains(ckRecord.recordID.recordName)
            // Deleted here: the deletion follows.
            if isWaiting, record(for: ckRecord.recordID) == nil { continue }
            do {
                _ = try receive(ckRecord, hasPendingSave: isWaiting)
            } catch {
                outcome.skipped.append((ckRecord.recordID, error))
            }
        }
        knownFields = CloudKitRecordMapper.knownFields
        let replaced = replaceCopiesOfProjectStatuses()
        let changed = edited.intersection(edits.keys).union(replaced)
        edits = [:]
        outcome.pending = changed.map { pendingChange(for: CloudKitRecordMapper.recordID(for: $0)) }
        outcome.pending += finishFetch().pending
        outcome.changes = before.subtracting(records.keys).map { .delete($0) } + records.values.map { .save($0) }
        return outcome
    }

    // MARK: Statuses of Projects

    /// Without `Status.projectID` the Statuses of all Projects look like those of Tasks without a Project. So each
    /// Project worked with copies of them, and a change by the user saved copies, or Tasks in them. Now the
    /// originals are known: they take over what the user changed, and the Tasks. Returns the changed records.
    private mutating func replaceCopiesOfProjectStatuses() -> Set<TrackerRecordID> {
        var changed: Set<TrackerRecordID> = []
        let originals = allStatuses.filter { $0.projectID != nil }
        for case .project(let project) in Array(records.values) {
            var replaced: [Status.ID: Status] = [:]
            for original in originals {
                let copy = TrackerRecordID(
                    kind: .status, name: Status.copyID(of: original.id, in: project.id).uuidString)
                replaced[Status.copyID(of: original.id, in: project.id)] = original
                if original.projectID == project.id, let edit = edits[copy] {
                    let id = TrackerRecord.status(original).id
                    records[id] = apply(edit, of: copy, to: original).map { .status($0) }
                    changed.insert(id)
                }
                records[copy] = nil
                edits[copy] = nil
            }
            changed.formUnion(moveTasks(of: project.id, outOf: replaced))
        }
        return changed
    }

    private var allStatuses: [Status] {
        records.values.compactMap { if case .status(let status) = $0 { status } else { nil } }
    }

    /// `original` with what the user changed in its copy; nil when the user deleted the copy.
    private func apply(_ edit: Edit, of copy: TrackerRecordID, to original: Status) -> Status? {
        guard case .status(let edited) = records[copy] else { return nil }
        guard case .status(let base) = edit.base else { return original }
        var result = original
        if edited.name != base.name { result.name = edited.name }
        if edited.position != base.position { result.position = edited.position }
        if edited.category != base.category { result.category = edited.category }
        return result
    }

    /// Moves the Tasks of a Project out of copies that are gone (`replaced`: the original of each).
    private mutating func moveTasks(
        of projectID: Project.ID, outOf replaced: [Status.ID: Status]
    ) -> Set<TrackerRecordID> {
        var moved: Set<TrackerRecordID> = []
        let own = Self.ordered(allStatuses.filter { $0.projectID == projectID })
        // A Project without its own set gets copies of the shared one, and its Tasks follow.
        let set = own.isEmpty ? Self.ordered(allStatuses.filter { $0.projectID == nil }) : own
        for case .task(var task) in Array(records.values) where task.projectID == projectID {
            guard let original = replaced[task.statusID] else { continue }
            guard let status = set.first(where: { $0.id == original.id }) ?? set.counterpart(of: original)
            else { continue }
            task.statusID = status.id
            records[TrackerRecord.task(task).id] = .task(task)
            moved.insert(TrackerRecord.task(task).id)
        }
        return moved
    }

    private static func ordered(_ statuses: [Status]) -> [Status] {
        statuses.sorted { ($0.category, $0.position, $0.name) < ($1.category, $1.position, $1.name) }
    }
}
