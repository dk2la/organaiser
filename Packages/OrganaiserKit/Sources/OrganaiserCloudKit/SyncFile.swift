import CloudKit
import Foundation
import OrganaiserCore

/// What the adapter keeps on disk, and the rules for changing it: the records, the CloudKit system fields
/// of each record on the server (by record name, so saves carry the server's change tag), the engine's
/// state, the provisional records and the records CloudKit refused.
///
/// It is `Codable` for the JSON files of earlier versions; `SyncFileOnDisk` keeps it in a database.
struct SyncFile: Codable {
    var records: TrackedValues<TrackerRecordID, TrackerRecord> = [:]
    var systemFields: TrackedValues<String, Data> = [:]
    var engineState: CKSyncEngine.State.Serialization? {
        didSet { isEngineStateSaved = false }
    }
    var provisional = ProvisionalRecords()
    /// Names of the records whose save or deletion CloudKit refused. The engine forgets them, so they are
    /// queued again on the next sync or launch.
    var refused: Set<String> = []
    /// Records the server has and this version of the app cannot read.
    var unreadable: Set<TrackerRecordID> = []
    /// Whether the file of the builds that did not sync was brought in. Saved together with its records,
    /// so that Tasks deleted later do not come back.
    var hasImportedLocalFile = false
    /// The records changed or deleted here that iCloud has yet to get, and whether an Actor did it, not a repair. The
    /// engine forgets its queue when the user leaves the account.
    var unsent: TrackedValues<TrackerRecordID, Bool> = [:]
    /// The account all this belongs to, when the user signed out of it and the unsent changes could not be set aside.
    /// Nothing is uploaded until the user signs in again.
    var keptFor: String?
    /// Names of the files that were set aside and are in `records` again (see `SyncFile+Account`): one that could not
    /// be removed is not brought back a second time.
    var broughtBack: Set<String> = []
    /// The record types and fields every record here was read with. When this version knows more, it has to
    /// fetch everything again (see `SyncFile+Refetch`).
    var knownFields = CloudKitRecordMapper.knownFields
    /// What changed on this device while that is outstanding.
    var edits: [TrackerRecordID: Edit] = [:]
    /// Names of the records the engine brought since the app started. Not saved: a restart fetches everything anew.
    var delivered: Set<String> = []

    /// What `SyncFileOnDisk` has to know to write only what changed (see `SyncFile+Disk`).
    var saved: Saved?
    var isEngineStateSaved = false

    /// A record that was changed on this device while records may lack fields.
    struct Edit: Codable, Equatable {
        /// The record before the change, with the server's values once they are known; nil for a new record.
        var base: TrackerRecord?
    }

    enum CodingKeys: String, CodingKey {
        case records, systemFields, engineState, provisional, refused, unreadable, hasImportedLocalFile
        case unsent, keptFor, broughtBack, knownFields, edits
    }

    init() {}

    /// Files written by an older version have only the first three.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        records = TrackedValues(
            try container.decode([TrackerRecordID: TrackerRecord].self, forKey: .records), isSaved: false)
        systemFields = TrackedValues(try container.decode([String: Data].self, forKey: .systemFields), isSaved: false)
        engineState = try container.decodeIfPresent(CKSyncEngine.State.Serialization.self, forKey: .engineState)
        provisional = try container.decodeIfPresent(ProvisionalRecords.self, forKey: .provisional)
            ?? ProvisionalRecords()
        refused = try container.decodeIfPresent(Set<String>.self, forKey: .refused) ?? []
        unreadable = try container.decodeIfPresent(Set<TrackerRecordID>.self, forKey: .unreadable) ?? []
        hasImportedLocalFile = try container.decodeIfPresent(Bool.self, forKey: .hasImportedLocalFile) ?? false
        unsent = TrackedValues(
            try container.decodeIfPresent([TrackerRecordID: Bool].self, forKey: .unsent) ?? [:], isSaved: false)
        keptFor = try container.decodeIfPresent(String.self, forKey: .keptFor)
        broughtBack = try container.decodeIfPresent(Set<String>.self, forKey: .broughtBack) ?? []
        // This version stores records without the fields only a newer one knows.
        knownFields = (try container.decodeIfPresent(Set<String>.self, forKey: .knownFields) ?? Self.oldestFields)
            .intersection(CloudKitRecordMapper.knownFields)
        edits = needsRefetch ? try container.decodeIfPresent([TrackerRecordID: Edit].self, forKey: .edits) ?? [:] : [:]
    }

    func record(for recordID: CKRecord.ID) -> TrackerRecord? {
        CloudKitRecordMapper.trackerRecordID(for: recordID).flatMap { records[$0] }
    }

    // MARK: Changes on this device

    /// Stores the changes and returns what to upload.
    mutating func store(_ changes: [TrackerChange]) -> [CKSyncEngine.PendingRecordZoneChange] {
        var pending: [CKSyncEngine.PendingRecordZoneChange] = []
        let isByUser = Self.isByUser(changes)
        for change in changes {
            switch change {
            case .save(let record):
                noteEdit(of: record.id)
                records[record.id] = record
                unsent[record.id] = isByUser || unsent[record.id] ?? false
                provisional.saved(record.id)
                if !isHeld(record.id) { pending.append(.saveRecord(CloudKitRecordMapper.recordID(for: record.id))) }
            case .saveProvisional(let record):
                guard records[record.id] == nil else { continue }
                records[record.id] = record
                provisional.add(record.id)
            case .delete(let id):
                noteEdit(of: id)
                records[id] = nil
                unsent[id] = isByUser || unsent[id] ?? false
                // What the user deleted stays deleted, whatever iCloud has. Only its Statuses win on a new device.
                if isByUser, id.kind != .status { provisional.serverHas(id) }
                if !isHeld(id) { pending.append(.deleteRecord(CloudKitRecordMapper.recordID(for: id))) }
            }
        }
        return pending
    }

    /// Brings in the records of the builds that did not sync, with their ids. A record that is already here
    /// stays as it is. The imported ones are provisional: where iCloud has the same record, it may be newer
    /// (a second Mac set up from the first, a lost sync file), so iCloud's copy wins. Task key counters are
    /// not: of those the higher one wins (`resolve`).
    mutating func importLocalFile(_ imported: [TrackerRecord]) {
        _ = store(imported.filter { records[$0.id] == nil && !unreadable.contains($0.id) }.map {
            $0.id.kind == .taskKeyCounter ? .save($0) : .saveProvisional($0)
        })
        hasImportedLocalFile = true
    }

    /// Whether the record is provisional and the server's records are not known yet.
    func isHeld(_ id: TrackerRecordID) -> Bool {
        provisional.awaitsFetch && provisional.contains(id)
    }

    // MARK: Changes from the server

    /// Takes in a record the server has. `queued` are the names of the records with a change that waits to be sent
    /// (see `waiting(in:)`).
    /// Returns the copy that was kept, or nil when the record was deleted here: the deletion wins and follows, and
    /// the other devices remove the record too.
    mutating func receive(_ ckRecord: CKRecord, queued: Set<String>) throws -> TrackerRecord? {
        let name = ckRecord.recordID.recordName
        let isWaiting = queued.contains(name) || refused.contains(name)
        if isWaiting, record(for: ckRecord.recordID) == nil { return nil }
        return try receive(ckRecord, hasPendingSave: isWaiting)
    }

    /// Stores a record from the server and returns the copy that was kept.
    /// `hasPendingSave`: a local edit is waiting to be sent, so it is newer than what the server has.
    /// Such an edit keeps the server's values in the fields this device did not know when it stored the record.
    mutating func receive(_ ckRecord: CKRecord, hasPendingSave: Bool) throws -> TrackerRecord {
        if needsRefetch { delivered.insert(ckRecord.recordID.recordName) }
        let server: TrackerRecord
        do {
            server = try CloudKitRecordMapper.trackerRecord(from: ckRecord)
        } catch {
            if let id = CloudKitRecordMapper.trackerRecordID(for: ckRecord.recordID) {
                unreadable.insert(id)
                provisional.serverHas(id)
            }
            throw error
        }
        unreadable.remove(server.id)
        systemFields[ckRecord.recordID.recordName] = Self.systemFields(of: ckRecord)
        let localWins = (hasPendingSave || edits[server.id] != nil) && !provisional.contains(server.id)
        let local = localWins ? try records[server.id].map { try complete($0, with: server) } : nil
        let kept = Self.resolve(local: local, server: server)
        records[server.id] = kept
        if kept == server { unsent[server.id] = nil }
        provisional.serverHas(server.id)
        return kept
    }

    /// Returns the id of the removed record.
    mutating func receiveDeletion(of recordID: CKRecord.ID) -> TrackerRecordID? {
        guard let id = CloudKitRecordMapper.trackerRecordID(for: recordID) else { return nil }
        if needsRefetch { delivered.insert(recordID.recordName) }
        edits[id] = nil
        records[id] = nil
        unsent[id] = nil
        // Otherwise it would count as deleted here, should another device bring it back.
        refused.remove(recordID.recordName)
        systemFields[recordID.recordName] = nil
        unreadable.remove(id)
        provisional.serverHas(id)
        return id
    }

    /// Whether a Task in an unknown Status means that the Status was deleted.
    var hasEverything: Bool { !needsRefetch && !unreadable.contains { $0.kind == .status } }

    /// Settles the provisional records once everything the server has was fetched.
    /// Not before a refetch: a Status without its Project counts for the wrong set.
    mutating func finishFetch() -> (dropped: [TrackerRecordID], pending: [CKSyncEngine.PendingRecordZoneChange]) {
        guard !needsRefetch else { return ([], []) }
        // The deletion of a provisional record that the server does not have either is done.
        unsent.removeAll { id, _ in records[id] == nil && provisional.contains(id) }
        let onServer = Set(records.keys.filter {
            systemFields[CloudKitRecordMapper.recordID(for: $0).recordName] != nil
        }).union(unreadable)
        let settled = provisional.settle(records: records.all, onServer: onServer)
        for id in settled.dropped { records[id] = nil }
        return (settled.dropped, settled.toUpload.map { .saveRecord(CloudKitRecordMapper.recordID(for: $0)) })
    }

    /// Which copy of a record to keep when this device and the server disagree.
    static func resolve(local: TrackerRecord?, server: TrackerRecord) -> TrackerRecord {
        guard let local else { return server }
        if case .taskKeyCounter(let mine) = local, case .taskKeyCounter(let theirs) = server {
            // Numbers are never reused: keep the higher counter.
            return mine.lastNumber >= theirs.lastNumber ? local : server
        }
        return local
    }

    static func systemFields(of record: CKRecord) -> Data {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: archiver)
        archiver.finishEncoding()
        return archiver.encodedData
    }

    /// The data belongs to an iCloud account that is no longer used here, or was deleted there. The local file stays
    /// imported (but see `SyncFileOnDisk.leave`).
    mutating func removeAccountData() {
        records = [:]
        systemFields = [:]
        provisional = ProvisionalRecords()
        refused = []
        unreadable = []
        knownFields = CloudKitRecordMapper.knownFields
        edits = [:]
        unsent = [:]
        keptFor = nil
    }

    // MARK: Uploads

    /// CloudKit took the save or the deletion.
    mutating func uploaded(_ recordID: CKRecord.ID) {
        refused.remove(recordID.recordName)
        if let id = CloudKitRecordMapper.trackerRecordID(for: recordID) { provisional.serverHas(id) }
    }

    /// The server does not have the record any more. Should it come back here, it is a new one.
    mutating func deletionUploaded(_ recordID: CKRecord.ID) {
        uploaded(recordID)
        systemFields[recordID.recordName] = nil
        // Brought back here meanwhile, it still has to be sent.
        if let id = CloudKitRecordMapper.trackerRecordID(for: recordID), records[id] == nil { unsent[id] = nil }
    }

    struct FailedUpload {
        var sendAgain: [CKRecord.ID] = []
        /// The most records the next batches may hold; nil = unchanged.
        var batchLimit: Int?
        /// Whether the Tracker zone has to be created first.
        var needsZone = false
        /// Records that now have the server's values.
        var reported: [TrackerChange] = []
        var problem: SyncProblem?
    }

    /// Decides what happens to records CloudKit did not take: a conflict is merged, a batch that was too large
    /// is sent again in smaller parts, and what CloudKit refuses for good is remembered in `refused` and reported.
    mutating func uploadFailed(
        _ failures: [(recordID: CKRecord.ID, error: CKError)], batchSize: Int
    ) -> FailedUpload {
        var outcome = FailedUpload()
        let smallerLimit = UploadBatch.limit(afterRejecting: batchSize)
        for (recordID, error) in failures {
            switch error.code {
            case .serverRecordChanged:
                // Another device saved this record first: merge, then send again on top of its version.
                mergeConflict(recordID, with: error.serverRecord, outcome: &outcome)
            case .zoneNotFound, .unknownItem:
                // Deleted on the server, still here: send it again as a new record.
                systemFields[recordID.recordName] = nil
                outcome.needsZone = outcome.needsZone || error.code == .zoneNotFound
                outcome.sendAgain.append(recordID)
            case .batchRequestFailed:
                // Another record made the batch fail.
                outcome.sendAgain.append(recordID)
            case .limitExceeded where smallerLimit != nil:
                outcome.sendAgain.append(recordID)
                outcome.batchLimit = smallerLimit
            default:
                guard let problem = SyncProblem(uploadError: error) else { continue }
                refused.insert(recordID.recordName)
                outcome.problem = problem
            }
        }
        return outcome
    }

    /// Keeps the server's change tag and the resolved value of a record both sides changed.
    private mutating func mergeConflict(
        _ recordID: CKRecord.ID, with serverRecord: CKRecord?, outcome: inout FailedUpload
    ) {
        // Deleted here meanwhile: the queued deletion follows.
        guard let local = record(for: recordID) else { return }
        guard let serverRecord, let server = try? CloudKitRecordMapper.trackerRecord(from: serverRecord),
              let kept = try? receive(serverRecord, hasPendingSave: true) else {
            // Written by a newer version: sending ours again would only conflict again.
            refused.insert(recordID.recordName)
            outcome.problem = .unreadableRecord
            return
        }
        if kept != local { outcome.reported.append(.save(kept)) }
        if kept != server { outcome.sendAgain.append(recordID) }
    }

    func pendingChange(for recordID: CKRecord.ID) -> CKSyncEngine.PendingRecordZoneChange {
        record(for: recordID) == nil ? .deleteRecord(recordID) : .saveRecord(recordID)
    }

    /// What to queue when the engine starts: the refused changes and every record the server does not have,
    /// except provisional ones it was not asked about yet.
    /// The engine saves its own queue later than this file is saved, so it may have forgotten some of them.
    var changesToQueueAtLaunch: [CKSyncEngine.PendingRecordZoneChange] {
        let ready = records.keys.filter { !isHeld($0) && !unreadable.contains($0) }
        let new = ready.map(CloudKitRecordMapper.recordID(for:)).filter {
            systemFields[$0.recordName] == nil && !refused.contains($0.recordName)
        }
        return refusedChanges + new.map { .saveRecord($0) }
            + unsentDeletions.map { .deleteRecord(CloudKitRecordMapper.recordID(for: $0)) }
    }

    /// The refused changes, to queue them again.
    var refusedChanges: [CKSyncEngine.PendingRecordZoneChange] {
        refused.map { pendingChange(for: CKRecord.ID(recordName: $0, zoneID: CloudKitRecordMapper.zoneID)) }
    }
}
