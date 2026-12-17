import CloudKit
import Foundation
import OrganaiserCore
import os

/// The production storage adapter (ADR 0001): Tracker data in a local file, synced with the
/// user's private CloudKit database through `CKSyncEngine`.
///
/// It is local-first: `apply` saves to the file and returns at once; the engine sends the
/// changes when the network and the iCloud account allow, also after a restart (its state is
/// saved in the same file). Changes fetched from other devices are saved and then reported
/// through `remoteChanges()`. No CloudKit type leaves this module.
///
/// Conflicts: the record this device is sending wins over the server's copy, except Task key
/// counters, where the higher number wins. Duplicate Task keys are repaired by the command layer.
///
/// Needs the iCloud (CloudKit) entitlement for `containerIdentifier`: without it CloudKit
/// traps, so the apps use `FileTrackerStore` in unsigned builds.
public actor CloudKitTrackerStore: TrackerStore {
    private let containerIdentifier: String
    private let file: URL
    private let logger = Logger(subsystem: "com.dk2la.organaiser", category: "sync")

    private var data: SyncFile?
    private var engine: CKSyncEngine?
    private var subscribers: [UUID: AsyncStream<[TrackerChange]>.Continuation] = [:]

    public init(containerIdentifier: String, file: URL) {
        self.containerIdentifier = containerIdentifier
        self.file = file
    }

    // MARK: TrackerStore

    public func load() async throws -> [TrackerRecord] {
        try start()
        return Array(try loadedData().records.values)
    }

    public func apply(_ changes: [TrackerChange]) async throws {
        try start()
        var updated = try loadedData()
        var pending: [CKSyncEngine.PendingRecordZoneChange] = []
        for change in changes {
            switch change {
            case .save(let record):
                updated.records[record.id] = record
                pending.append(.saveRecord(CloudKitRecordMapper.recordID(for: record.id)))
            case .delete(let id):
                updated.records[id] = nil
                pending.append(.deleteRecord(CloudKitRecordMapper.recordID(for: id)))
            }
        }
        try save(updated)
        engine?.state.add(pendingRecordZoneChanges: pending)
    }

    public func remoteChanges() async -> AsyncStream<[TrackerChange]> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<[TrackerChange]>.makeStream()
        continuation.onTermination = { [weak self] _ in
            _Concurrency.Task { await self?.unsubscribe(id) }
        }
        subscribers[id] = continuation
        return stream
    }

    /// Fetches and sends now, e.g. when the app becomes active. Pushes normally trigger this.
    public func syncNow() async {
        guard let engine else { return }
        do {
            try await engine.fetchChanges()
            try await engine.sendChanges()
        } catch {
            logger.error("Sync failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Local file

    private func loadedData() throws -> SyncFile {
        if let data { return data }
        var loaded = SyncFile()
        if FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) {
            loaded = try JSONDecoder().decode(SyncFile.self, from: Data(contentsOf: file))
        }
        data = loaded
        return loaded
    }

    private func save(_ updated: SyncFile) throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(updated).write(to: file, options: .atomic)
        data = updated
    }

    /// Saves without throwing, for engine callbacks that cannot report an error.
    private func saveLogging(_ updated: SyncFile) {
        do {
            try save(updated)
        } catch {
            data = updated
            logger.error("Could not save Tracker data: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Engine

    private func start() throws {
        guard engine == nil else { return }
        let stored = try loadedData()
        let container = CKContainer(identifier: containerIdentifier)
        let configuration = CKSyncEngine.Configuration(
            database: container.privateCloudDatabase,
            stateSerialization: stored.engineState,
            delegate: self
        )
        let engine = CKSyncEngine(configuration)
        self.engine = engine
        if stored.engineState == nil {
            // First start on this device: make sure the zone exists before the first records arrive.
            engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: CloudKitRecordMapper.zoneID))])
        }
    }

    private func report(_ changes: [TrackerChange]) {
        guard !changes.isEmpty else { return }
        for subscriber in subscribers.values { subscriber.yield(changes) }
    }

    private func unsubscribe(_ id: UUID) {
        subscribers[id] = nil
    }

    /// The CloudKit record to send for a local record: the last known server record
    /// (so the save carries its change tag) with the current values written over it.
    private func ckRecord(for recordID: CKRecord.ID) -> CKRecord? {
        guard let id = CloudKitRecordMapper.trackerRecordID(for: recordID),
              let record = data?.records[id] else { return nil }
        do {
            let ckRecord = data?.systemFields[recordID.recordName].flatMap(Self.record(fromSystemFields:))
                ?? CKRecord(recordType: CloudKitRecordMapper.schema(for: id.kind).recordType, recordID: recordID)
            try CloudKitRecordMapper.write(record, into: ckRecord)
            return ckRecord
        } catch {
            logger.error("Could not map \(recordID.recordName, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private static func systemFields(of record: CKRecord) -> Data {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: archiver)
        archiver.finishEncoding()
        return archiver.encodedData
    }

    private static func record(fromSystemFields data: Data) -> CKRecord? {
        guard let unarchiver = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        unarchiver.requiresSecureCoding = true
        return CKRecord(coder: unarchiver)
    }
}

// MARK: - CKSyncEngineDelegate

extension CloudKitTrackerStore: CKSyncEngineDelegate {
    public func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        switch event {
        case .stateUpdate(let update):
            guard var updated = try? loadedData() else { return }
            updated.engineState = update.stateSerialization
            saveLogging(updated)
        case .accountChange(let change):
            handleAccountChange(change, engine: syncEngine)
        case .fetchedDatabaseChanges(let changes):
            handleFetchedDatabaseChanges(changes, engine: syncEngine)
        case .fetchedRecordZoneChanges(let changes):
            handleFetchedRecordZoneChanges(changes, engine: syncEngine)
        case .sentRecordZoneChanges(let sent):
            handleSentRecordZoneChanges(sent, engine: syncEngine)
        case .sentDatabaseChanges, .willFetchChanges, .willFetchRecordZoneChanges, .didFetchRecordZoneChanges,
             .didFetchChanges, .willSendChanges, .didSendChanges:
            break
        @unknown default:
            logger.info("Unknown sync event: \(event.description, privacy: .public)")
        }
    }

    public func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let pending = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        guard !pending.isEmpty else { return nil }
        var toSave: [CKRecord] = []
        var toDelete: [CKRecord.ID] = []
        var gone: [CKSyncEngine.PendingRecordZoneChange] = []
        for change in pending {
            switch change {
            case .saveRecord(let recordID):
                if let record = ckRecord(for: recordID) { toSave.append(record) } else { gone.append(change) }
            case .deleteRecord(let recordID):
                toDelete.append(recordID)
            @unknown default:
                break
            }
        }
        // A record deleted locally after its save was queued has nothing left to send.
        syncEngine.state.remove(pendingRecordZoneChanges: gone)
        guard !toSave.isEmpty || !toDelete.isEmpty else { return nil }
        return CKSyncEngine.RecordZoneChangeBatch(recordsToSave: toSave, recordIDsToDelete: toDelete)
    }

    private func handleAccountChange(_ change: CKSyncEngine.Event.AccountChange, engine: CKSyncEngine) {
        switch change.changeType {
        case .signIn:
            // Upload what was created on this device while no account was signed in.
            reuploadEverything(engine: engine)
        case .signOut, .switchAccounts:
            // The data belongs to the previous account: remove it from this device.
            deleteLocalData()
        @unknown default:
            break
        }
    }

    private func handleFetchedDatabaseChanges(_ changes: CKSyncEngine.Event.FetchedDatabaseChanges, engine: CKSyncEngine) {
        for deletion in changes.deletions where deletion.zoneID == CloudKitRecordMapper.zoneID {
            if deletion.reason == .encryptedDataReset {
                // The user reset their encrypted iCloud data: the local copy is all that is left.
                reuploadEverything(engine: engine)
            } else {
                // The zone was deleted (e.g. the user removed the app's iCloud data).
                deleteLocalData()
            }
        }
    }

    private func handleFetchedRecordZoneChanges(
        _ changes: CKSyncEngine.Event.FetchedRecordZoneChanges, engine: CKSyncEngine
    ) {
        guard var updated = try? loadedData() else { return }
        let pendingSaves = Set(engine.state.pendingRecordZoneChanges.compactMap { change -> String? in
            if case .saveRecord(let id) = change { return id.recordName }
            return nil
        })
        var reported: [TrackerChange] = []
        for modification in changes.modifications {
            let ckRecord = modification.record
            guard let server = decode(ckRecord) else { continue }
            updated.systemFields[ckRecord.recordID.recordName] = Self.systemFields(of: ckRecord)
            // A local edit that is still waiting to be sent is newer than what the server has.
            let local = pendingSaves.contains(ckRecord.recordID.recordName) ? updated.records[server.id] : nil
            let kept = Self.resolve(local: local, server: server)
            updated.records[kept.id] = kept
            reported.append(.save(kept))
        }
        for deletion in changes.deletions {
            guard let id = CloudKitRecordMapper.trackerRecordID(for: deletion.recordID) else { continue }
            updated.records[id] = nil
            updated.systemFields[deletion.recordID.recordName] = nil
            reported.append(.delete(id))
        }
        saveLogging(updated)
        report(reported)
    }

    private func handleSentRecordZoneChanges(_ sent: CKSyncEngine.Event.SentRecordZoneChanges, engine: CKSyncEngine) {
        guard var updated = try? loadedData() else { return }
        for record in sent.savedRecords {
            updated.systemFields[record.recordID.recordName] = Self.systemFields(of: record)
        }
        var retry: [CKSyncEngine.PendingRecordZoneChange] = []
        var createZone = false
        var reported: [TrackerChange] = []
        for failure in sent.failedRecordSaves {
            let recordID = failure.record.recordID
            switch failure.error.code {
            case .serverRecordChanged:
                // Another device saved this record first: merge, then send again on top of its version.
                guard let serverRecord = failure.error.serverRecord, let server = decode(serverRecord) else { continue }
                updated.systemFields[recordID.recordName] = Self.systemFields(of: serverRecord)
                let local = updated.records[server.id]
                let kept = Self.resolve(local: local, server: server)
                updated.records[kept.id] = kept
                if kept != local { reported.append(.save(kept)) }
                if kept != server { retry.append(.saveRecord(recordID)) }
            case .zoneNotFound:
                createZone = true
                updated.systemFields[recordID.recordName] = nil
                retry.append(.saveRecord(recordID))
            case .unknownItem:
                // Deleted on the server, still here: send it again as a new record.
                updated.systemFields[recordID.recordName] = nil
                retry.append(.saveRecord(recordID))
            case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable, .notAuthenticated,
                 .operationCancelled, .requestRateLimited:
                // The engine retries these itself.
                logger.info("Send will be retried: \(failure.error.localizedDescription, privacy: .public)")
            default:
                logger.error(
                    "Could not save \(recordID.recordName, privacy: .public): \(failure.error.localizedDescription, privacy: .public)")
            }
        }
        saveLogging(updated)
        if createZone {
            engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: CloudKitRecordMapper.zoneID))])
        }
        engine.state.add(pendingRecordZoneChanges: retry)
        report(reported)
    }

    private func reuploadEverything(engine: CKSyncEngine) {
        guard var updated = try? loadedData() else { return }
        updated.systemFields = [:]
        saveLogging(updated)
        engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: CloudKitRecordMapper.zoneID))])
        engine.state.add(pendingRecordZoneChanges: updated.records.keys.map {
            .saveRecord(CloudKitRecordMapper.recordID(for: $0))
        })
    }

    private func deleteLocalData() {
        guard let current = try? loadedData() else { return }
        var cleared = current
        cleared.records = [:]
        cleared.systemFields = [:]
        saveLogging(cleared)
        report(current.records.keys.map { .delete($0) })
    }

    private func decode(_ ckRecord: CKRecord) -> TrackerRecord? {
        do {
            return try CloudKitRecordMapper.trackerRecord(from: ckRecord)
        } catch {
            logger.error(
                "Skipped \(ckRecord.recordID.recordName, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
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
}

/// What the adapter keeps on disk: the records, the CloudKit system fields of each record
/// (by record name, so saves carry the server's change tag) and the engine's state.
struct SyncFile: Codable {
    var records: [TrackerRecordID: TrackerRecord] = [:]
    var systemFields: [String: Data] = [:]
    var engineState: CKSyncEngine.State.Serialization?
}
