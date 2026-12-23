import CloudKit
import Foundation
import OrganaiserCore
import os

/// The production storage adapter: Tracker data in a local file, synced with the
/// user's private CloudKit database through `CKSyncEngine`.
///
/// It is local-first: `apply` saves to the file and returns at once; the engine sends the
/// changes when the network and the iCloud account allow, also after a restart (its state is
/// saved in the same file). Changes fetched from other devices are saved and then reported
/// through `remoteChanges()`. No CloudKit type leaves this module.
///
/// Conflicts: the record this device is sending wins over the server's copy, except Task key
/// counters, where the higher number wins, and provisional records, which always lose
/// (`ProvisionalRecords`). Duplicate Task keys are repaired by the command layer.
///
/// While there are unsettled provisional records (a new device) nothing is sent until everything the
/// server has was fetched once.
///
/// The first start imports the file of builds that did not sync (`SyncFileOnDisk`), so its records are there
/// at once, also without an iCloud account.
///
/// Errors the engine does not retry are reported through `syncProblems()`; the refused records are sent
/// again on the next `syncNow()` or launch.
///
/// Needs the iCloud (CloudKit) entitlement for `containerIdentifier`: without it CloudKit
/// traps, so the apps use `FileTrackerStore` in unsigned builds.
public actor CloudKitTrackerStore: TrackerStore {
    private let containerIdentifier: String
    private let disk: SyncFileOnDisk
    let logger = Logger(subsystem: "com.dk2la.organaiser", category: "sync")

    private var data: SyncFile?
    private var engine: CKSyncEngine?
    private var subscribers: [UUID: AsyncStream<RemoteChanges>.Continuation] = [:]
    /// The most records one batch may hold: lower after CloudKit found a batch too large.
    var batchLimit = UploadBatch.recordLimit
    /// Whether fetching the Tracker zone failed since `fetchEverything` started.
    var zoneFetchFailed = false
    private var isFetchingFirst = false
    private var problems: [ProblemSource: SyncProblem] = [:]
    private var problemSubscribers: [UUID: AsyncStream<SyncProblem?>.Continuation] = [:]

    /// Where a problem comes from, most important first.
    enum ProblemSource: CaseIterable {
        case localFile, localFileImport, upload, zone, fetch, unreadableRecord
    }

    /// `localFile` is where `FileTrackerStore` kept the data of builds that did not sync: the first start
    /// imports it once and never changes it.
    public init(containerIdentifier: String, file: URL, importing localFile: URL? = nil) {
        self.containerIdentifier = containerIdentifier
        self.disk = SyncFileOnDisk(url: file, localFile: localFile)
    }

    // MARK: TrackerStore

    public func load() async throws -> [TrackerRecord] {
        try start()
        return Array(try loadedData().records.values)
    }

    public func apply(_ changes: [TrackerChange]) async throws {
        try start()
        var updated = try loadedData()
        let pending = updated.store(changes)
        try save(updated)
        engine?.state.add(pendingRecordZoneChanges: pending)
        let addsProvisional = changes.contains { if case .saveProvisional = $0 { true } else { false } }
        if addsProvisional, updated.provisional.awaitsFetch { startFirstFetch() }
    }

    public func remoteChanges() async -> AsyncStream<RemoteChanges> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<RemoteChanges>.makeStream()
        continuation.onTermination = { [weak self] _ in
            _Concurrency.Task { await self?.unsubscribe(id) }
        }
        subscribers[id] = continuation
        return stream
    }

    /// The sync problem the user should know about, now and whenever it changes; nil when there is none.
    public func syncProblems() -> AsyncStream<SyncProblem?> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<SyncProblem?>.makeStream(bufferingPolicy: .bufferingNewest(1))
        continuation.onTermination = { [weak self] _ in
            _Concurrency.Task { await self?.unsubscribeFromProblems(id) }
        }
        problemSubscribers[id] = continuation
        continuation.yield(currentProblem)
        return stream
    }

    /// Fetches and sends now, e.g. when the app becomes active. Pushes normally trigger this.
    /// Records CloudKit refused earlier are tried again.
    public func syncNow() async {
        guard let engine else { return }
        queueRefusedAgain(engine: engine)
        if await fetchEverything(engine: engine) { await sendNow(engine: engine) }
    }

    // MARK: First fetch

    /// On a new device: finds out what the server has, so that uploads can start.
    /// Not awaited by callers: the engine must not be asked to fetch from inside its own callbacks.
    func startFirstFetch() {
        guard let engine, !isFetchingFirst else { return }
        isFetchingFirst = true
        _Concurrency.Task {
            let isFetched = await fetchEverything(engine: engine)
            isFetchingFirst = false
            guard isFetched else { return }
            if (try? loadedData())?.provisional.awaitsFetch == true {
                // What arrived made the command layer add provisional records: Statuses of Projects.
                startFirstFetch()
            } else {
                await sendNow(engine: engine)
            }
        }
    }

    /// Returns whether this device now has everything the server has.
    private func fetchEverything(engine: CKSyncEngine) async -> Bool {
        if (try? loadedData())?.provisional.awaitsFetch == true {
            // Without an account nothing is known about the server, so provisional records stay provisional.
            let status = try? await CKContainer(identifier: containerIdentifier).accountStatus()
            guard status == .available else { return false }
        }
        zoneFetchFailed = false
        do {
            try await engine.fetchChanges()
        } catch {
            logError("Could not fetch", error)
            if let problem = SyncProblem(fetchError: error) { setProblem(problem, for: .fetch) }
            return false
        }
        let unfetched = engine.state.zoneIDsWithUnfetchedServerChanges
        guard !zoneFetchFailed, !unfetched.contains(CloudKitRecordMapper.zoneID) else { return false }
        finishFetch(engine: engine)
        return true
    }

    /// This device has everything the server has: settles the provisional records and tells the command layer.
    func finishFetch(engine: CKSyncEngine) {
        setProblem(nil, for: .fetch)
        guard var updated = try? loadedData() else { return }
        var dropped: [TrackerRecordID] = []
        if updated.provisional.awaitsFetch {
            let settled = updated.finishFetch()
            dropped = settled.dropped
            saveLogging(updated)
            engine.state.add(pendingRecordZoneChanges: settled.pending)
        }
        report(RemoteChanges(dropped.map { .delete($0) }, isComplete: updated.hasEveryStatus))
    }

    func sendNow(engine: CKSyncEngine) async {
        do {
            try await engine.sendChanges()
        } catch {
            // What happened to each record arrives in `sentRecordZoneChanges`.
            logError("Could not send", error)
        }
    }

    private func queueRefusedAgain(engine: CKSyncEngine) {
        guard let pending = try? loadedData().refusedChanges, !pending.isEmpty else { return }
        engine.state.add(pendingRecordZoneChanges: pending)
    }

    // MARK: Problems

    private var currentProblem: SyncProblem? {
        ProblemSource.allCases.lazy.compactMap { self.problems[$0] }.first
    }

    func setProblem(_ problem: SyncProblem?, for source: ProblemSource) {
        let before = currentProblem
        problems[source] = problem
        guard currentProblem != before else { return }
        for subscriber in problemSubscribers.values { subscriber.yield(currentProblem) }
    }

    private func unsubscribeFromProblems(_ id: UUID) {
        problemSubscribers[id] = nil
    }

    // MARK: Local file

    func loadedData() throws -> SyncFile {
        if let data { return data }
        let loaded = try disk.load()
        data = loaded.file
        if let problem = loaded.importProblem {
            logger.error("Could not import the local file: \(problem.message, privacy: .public)")
            setProblem(problem, for: .localFileImport)
        }
        return loaded.file
    }

    private func save(_ updated: SyncFile) throws {
        try disk.save(updated)
        data = updated
    }

    /// Saves without throwing, for engine callbacks that cannot report an error.
    func saveLogging(_ updated: SyncFile) {
        do {
            try save(updated)
            setProblem(nil, for: .localFile)
        } catch {
            data = updated
            logError("Could not save Tracker data", error)
            setProblem(.localFile(error), for: .localFile)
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
        engine.state.add(pendingRecordZoneChanges: stored.changesToQueueAtLaunch)
        if stored.provisional.awaitsFetch { startFirstFetch() }
    }

    /// Reports a part of what is on the server; `finishFetch` reports when it is complete.
    func report(_ changes: [TrackerChange]) {
        guard !changes.isEmpty else { return }
        report(RemoteChanges(changes, isComplete: false))
    }

    func report(_ remote: RemoteChanges) {
        for subscriber in subscribers.values { subscriber.yield(remote) }
    }

    private func unsubscribe(_ id: UUID) {
        subscribers[id] = nil
    }

    /// The CloudKit record to send for a local record: the last known server record
    /// (so the save carries its change tag) with the current values written over it.
    func ckRecord(for record: TrackerRecord) throws -> CKRecord {
        let recordID = CloudKitRecordMapper.recordID(for: record.id)
        let ckRecord = data?.systemFields[recordID.recordName].flatMap(Self.record(fromSystemFields:))
            ?? CKRecord(recordType: CloudKitRecordMapper.schema(for: record.id.kind).recordType, recordID: recordID)
        try CloudKitRecordMapper.write(record, into: ckRecord)
        return ckRecord
    }

    private static func record(fromSystemFields data: Data) -> CKRecord? {
        guard let unarchiver = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        unarchiver.requiresSecureCoding = true
        return CKRecord(coder: unarchiver)
    }

    func logError(_ message: String, _ error: any Error) {
        logger.error("\(message, privacy: .public): \(error.localizedDescription, privacy: .public)")
    }
}
