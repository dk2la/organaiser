import CloudKit
import Foundation
@testable import OrganaiserCloudKit
import OrganaiserCore
import Testing

/// A temporary data folder, as the app has one in Application Support.
struct SyncFolder {
    let url = FileManager.default.temporaryDirectory.appending(path: "organaiser-tests-\(UUID().uuidString)")
    var localFile: URL { url.appending(path: "Tracker.json") }
    var syncFileOnDisk: SyncFileOnDisk {
        SyncFileOnDisk(url: url.appending(path: "Tracker-CloudKit.json"), localFile: localFile)
    }

    var diskWithoutSpaceToSetAside: SyncFileOnDisk {
        var disk = syncFileOnDisk
        disk.writeSetAside = { _, _ in throw CocoaError(.fileWriteOutOfSpace) }
        return disk
    }

    func appWithoutSync(now: Date = Date(timeIntervalSince1970: 1_800_000_000)) -> CommandLayer {
        CommandLayer(store: FileTrackerStore(file: localFile), clock: FixedWallClock(now: now))
    }

    /// A Capture that waits in the file of the builds that did not sync. Call it before the app reads the file.
    func addQueuedCapture() async throws -> Capture {
        let capture = Capture(
            id: UUID(), transcript: "", createdAt: Date(timeIntervalSince1970: 1_800_000_000), status: .queued)
        try await FileTrackerStore(file: localFile).apply([.save(.capture(capture))])
        return capture
    }

    /// Makes the local file one of a build that kept everything in JSON.
    func makeLocalFileOld() throws {
        let records = try #require(try FileTrackerStore.records(in: localFile))
        try JSONEncoder().encode(records).write(to: localFile)
        try removeDatabase(besides: localFile)
    }

    /// The same for the sync file. `change` makes its JSON what that build wrote.
    func makeSyncFileOld(_ change: (inout [String: Any]) -> Void = { _ in }) throws {
        let file = try JSONEncoder().encode(syncFileOnDisk.load().file)
        var json = try #require(try JSONSerialization.jsonObject(with: file) as? [String: Any])
        change(&json)
        try JSONSerialization.data(withJSONObject: json).write(to: syncFileOnDisk.url)
        try removeDatabase(besides: syncFileOnDisk.url)
    }

    private func removeDatabase(besides json: URL) throws {
        let name = TrackerDatabase.file(besides: json).lastPathComponent
        for file in try FileManager.default.contentsOfDirectory(atPath: url.path(percentEncoded: false))
        where file.hasPrefix(name) {
            try FileManager.default.removeItem(at: url.appending(path: file))
        }
    }

    /// Starts the app with sync; call it again to restart.
    /// `queue`: what the engine saved in its own state as still to upload.
    func appWithSync(
        now: Date = Date(timeIntervalSince1970: 1_800_000_000), queue: [TrackerRecordID] = [],
        canSetAside: Bool = true
    ) -> (commands: CommandLayer, store: EnginelessStore) {
        let store = EnginelessStore(
            disk: canSetAside ? syncFileOnDisk : diskWithoutSpaceToSetAside, queue: queue, canSetAside: canSetAside)
        return (CommandLayer(store: store, clock: FixedWallClock(now: now)), store)
    }

    func remove() { try? FileManager.default.removeItem(at: url) }
}

/// The CloudKit adapter's file and rules without the sync engine, which needs a signed app.
actor EnginelessStore: TrackerStore {
    private let disk: SyncFileOnDisk
    private let canSetAside: Bool
    private var data: SyncFile?
    /// The engine's queue. A restart loses it, as when the app is closed before the engine saved its state.
    private var pending: [CKRecord.ID: CKSyncEngine.PendingRecordZoneChange] = [:]
    private(set) var importProblem: SyncProblem?
    /// How many of iCloud's changes this device has.
    private var seen = 0
    private var subscriber: AsyncStream<RemoteChanges>.Continuation?
    private var isClosed = false

    init(disk: SyncFileOnDisk, queue: [TrackerRecordID] = [], canSetAside: Bool = true) {
        self.disk = disk
        self.canSetAside = canSetAside
        for id in queue.map(CloudKitRecordMapper.recordID(for:)) { pending[id] = .deleteRecord(id) }
    }

    func load() throws -> [TrackerRecord] { Array(try file().records.values) }

    /// The user quits the app. Call it before another app starts in the same folder and goes on: the command layer
    /// answers a sign-out on its own time, and only one that still runs can write that to the file.
    func close() { isClosed = true }

    func apply(_ changes: [TrackerChange]) throws {
        guard !isClosed else { return }
        var updated = try file()
        queue(updated.store(changes))
        try save(updated)
    }

    /// What the next upload would send.
    func recordsToUpload() throws -> [TrackerRecord] {
        let current = try file()
        return current.holdsUploads ? [] : pending.keys.compactMap(current.record(for:))
    }

    /// The deletions the next upload would send.
    func deletionsToUpload() throws -> [TrackerRecordID] {
        let current = try file()
        guard !current.holdsUploads else { return [] }
        return pending.filter { $0.value == .deleteRecord($0.key) && current.record(for: $0.key) == nil }.keys
            .compactMap(CloudKitRecordMapper.trackerRecordID(for:))
    }

    private func queue(_ changes: [CKSyncEngine.PendingRecordZoneChange]) {
        for change in changes { pending[UploadBatch.recordID(of: change)] = change }
    }

    func remoteChanges() -> AsyncStream<RemoteChanges> {
        let (stream, continuation) = AsyncStream<RemoteChanges>.makeStream()
        subscriber = continuation
        return stream
    }

    /// A fetch from iCloud brings these records; more batches follow unless it is complete.
    func fetch(_ records: [TrackerRecord], isComplete: Bool = true) throws {
        var updated = try file()
        var changes: [TrackerChange] = try records.map {
            let ckRecord = try CloudKitRecordMapper.makeCKRecord(for: $0)
            return .save(try updated.receive(ckRecord, hasPendingSave: pending[ckRecord.recordID] != nil))
        }
        if isComplete {
            let settled = updated.finishFetch()
            queue(settled.pending)
            changes += settled.dropped.map { .delete($0) }
        }
        try save(updated)
        subscriber?.yield(RemoteChanges(
            updated.changesToReport(changes), isComplete: isComplete && updated.hasEverything))
    }

    /// The engine brings everything that changed on the server since the last time.
    func fetch(from iCloud: ICloud) async throws {
        let new = await iCloud.changes(after: seen)
        seen = new.seen
        var updated = try file()
        let queued = updated.waiting(in: pending.values)
        var changes: [TrackerChange] = try new.saved.compactMap { record in
            try updated.receive(record, queued: queued).map { .save($0) }
        }
        changes += new.deleted.compactMap { updated.receiveDeletion(of: $0).map { .delete($0) } }
        let settled = updated.finishFetch()
        queue(settled.pending)
        changes += settled.dropped.map { .delete($0) }
        try save(updated)
        subscriber?.yield(RemoteChanges(updated.changesToReport(changes), isComplete: updated.hasEverything))
    }

    /// The engine sends what is queued; with a `limit` the network ends after so many records.
    func send(to iCloud: ICloud, limit: Int = .max) async throws {
        var updated = try file()
        guard !updated.holdsUploads, updated.keptFor == nil else { return }
        let sent = pending.keys.sorted { $0.recordName < $1.recordName }
        let deletions = pending.filter { $0.value == .deleteRecord($0.key) }
        for id in sent.prefix(limit) { pending[id] = nil }
        for id in sent.prefix(limit) {
            if let record = updated.record(for: id) {
                let ckRecord = try CloudKitRecordMapper.makeCKRecord(for: record)
                await iCloud.save(ckRecord)
                updated.saved(ckRecord)
            } else if deletions[id] != nil {
                await iCloud.delete(id)
                updated.deletionUploaded(id)
            }
        }
        try save(updated)
    }

    /// The engine brings the deletion of a record.
    func fetchDeletion(of id: TrackerRecordID) throws {
        var updated = try file()
        _ = updated.receiveDeletion(of: CloudKitRecordMapper.recordID(for: id))
        try save(updated)
        subscriber?.yield(RemoteChanges([.delete(id)], isComplete: updated.hasEverything))
    }

    /// Everything iCloud has was fetched again, as an updated app does once.
    func refetch(_ records: [TrackerRecord]) throws {
        var updated = try file()
        let outcome = updated.finishRefetch(
            try records.map(CloudKitRecordMapper.makeCKRecord(for:)), queued: updated.waiting(in: pending.values))
        queue(outcome.pending)
        try save(updated)
        subscriber?.yield(RemoteChanges(outcome.changes, isComplete: updated.hasEverything))
    }

    /// iCloud refuses everything that is queued, as when its storage is full.
    func refuseUploads() throws {
        var updated = try file()
        _ = updated.uploadFailed(pending.keys.map { ($0, CKError(.quotaExceeded)) }, batchSize: pending.count)
        pending = [:]
        try save(updated)
    }

    /// The user signed out of iCloud: this device forgets the account's data.
    func signOut(of account: String = "A", isSwitch: Bool = false) throws {
        let before = try file().records
        let left = disk.leave(CKRecord.ID(recordName: account), try file(), isSignOut: !isSwitch)
        #expect((left.problem == nil) == canSetAside)
        pending = [:]
        seen = 0
        try save(left.file)
        report(left.file, insteadOf: before, isComplete: !isSwitch)
    }

    func signIn(to account: String) throws {
        var updated = try file()
        let before = updated.records
        let problem = disk.enter(CKRecord.ID(recordName: account), &updated)
        if canSetAside { #expect(problem == nil) }
        try save(updated)
        disk.removeSetAside(in: updated)
        queue(updated.everythingToQueue)
        seen = 0
        report(updated, insteadOf: before, isComplete: false)
    }

    /// As the adapter does: the app also hears what is gone, or it would write the other account's records back.
    private func report(
        _ file: SyncFile, insteadOf before: TrackedValues<TrackerRecordID, TrackerRecord>, isComplete: Bool
    ) {
        let removed = before.keys.filter { file.records[$0] == nil }
        subscriber?.yield(RemoteChanges(
            removed.map { .delete($0) } + file.records.values.map { .save($0) }, isComplete: isComplete))
    }

    func file() throws -> SyncFile {
        if let data { return data }
        let loaded = try disk.load()
        importProblem = loaded.importProblem
        data = loaded.file
        queue(loaded.file.changesToQueueAtLaunch)
        return loaded.file
    }

    private func save(_ updated: SyncFile) throws {
        var updated = updated
        try disk.save(&updated)
        data = updated
    }
}
