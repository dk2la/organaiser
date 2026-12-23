import CloudKit
import Foundation
@testable import OrganaiserCloudKit
import OrganaiserCore

/// A temporary data folder, as the app has one in Application Support.
struct SyncFolder {
    let url = FileManager.default.temporaryDirectory.appending(path: "organaiser-tests-\(UUID().uuidString)")
    var localFile: URL { url.appending(path: "Tracker.json") }
    var syncFileOnDisk: SyncFileOnDisk {
        SyncFileOnDisk(url: url.appending(path: "Tracker-CloudKit.json"), localFile: localFile)
    }

    func appWithoutSync(now: Date = Date(timeIntervalSince1970: 1_800_000_000)) -> CommandLayer {
        CommandLayer(store: FileTrackerStore(file: localFile), clock: FixedWallClock(now: now))
    }

    /// Starts the app with sync; call it again to restart.
    func appWithSync(
        now: Date = Date(timeIntervalSince1970: 1_800_000_000)
    ) -> (commands: CommandLayer, store: EnginelessStore) {
        let store = EnginelessStore(disk: syncFileOnDisk)
        return (CommandLayer(store: store, clock: FixedWallClock(now: now)), store)
    }

    func remove() { try? FileManager.default.removeItem(at: url) }
}

/// The CloudKit adapter's file and rules without the sync engine, which needs a signed app.
actor EnginelessStore: TrackerStore {
    private let disk: SyncFileOnDisk
    private var data: SyncFile?
    /// The engine's queue. A restart loses it, as when the app is closed before the engine saved its state.
    private var pending: Set<CKRecord.ID> = []
    private(set) var importProblem: SyncProblem?
    private var subscriber: AsyncStream<RemoteChanges>.Continuation?

    init(disk: SyncFileOnDisk) { self.disk = disk }

    func load() throws -> [TrackerRecord] { Array(try file().records.values) }

    func apply(_ changes: [TrackerChange]) throws {
        var updated = try file()
        queue(updated.store(changes))
        try save(updated)
    }

    /// What the next upload would send.
    func recordsToUpload() throws -> [TrackerRecord] {
        let current = try file()
        return current.provisional.awaitsFetch ? [] : pending.compactMap(current.record(for:))
    }

    private func queue(_ changes: [CKSyncEngine.PendingRecordZoneChange]) {
        pending.formUnion(changes.map(UploadBatch.recordID(of:)))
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
            return .save(try updated.receive(ckRecord, hasPendingSave: pending.contains(ckRecord.recordID)))
        }
        if isComplete {
            let settled = updated.finishFetch()
            queue(settled.pending)
            changes += settled.dropped.map { .delete($0) }
        }
        try save(updated)
        subscriber?.yield(RemoteChanges(changes, isComplete: isComplete))
    }

    /// The user signed out of iCloud: this device forgets the account's data.
    func signOut() throws {
        var updated = try file()
        updated.removeAccountData()
        try save(updated)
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
        try disk.save(updated)
        data = updated
    }
}
