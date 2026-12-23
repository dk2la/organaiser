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
/// The same when an update of the app knows more fields than the version that stored the records: then
/// everything is fetched again first (`SyncFile+Refetch`).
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
    private let readAccountStatus: @Sendable () async throws -> CKAccountStatus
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
    private var isRefetching = false
    private var isRefetchScheduled = false
    private var problems: [ProblemSource: SyncProblem] = [:]
    private var problemSubscribers: [UUID: AsyncStream<SyncProblem?>.Continuation] = [:]

    /// Where a problem comes from, most important first.
    enum ProblemSource: CaseIterable {
        case localFile, localFileImport, upload, zone, fetch, unreadableRecord
    }

    /// `localFile` is where `FileTrackerStore` kept the data of builds that did not sync: the first start
    /// imports it once and never changes it.
    public init(containerIdentifier: String, file: URL, importing localFile: URL? = nil) {
        self.init(containerIdentifier: containerIdentifier, file: file, importing: localFile) {
            try await CKContainer(identifier: containerIdentifier).accountStatus()
        }
    }

    /// `accountStatus` stands in for iCloud's answer in tests.
    init(
        containerIdentifier: String, file: URL, importing localFile: URL? = nil,
        accountStatus: @escaping @Sendable () async throws -> CKAccountStatus
    ) {
        self.containerIdentifier = containerIdentifier
        self.readAccountStatus = accountStatus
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

    /// Asks iCloud for the account each time while this device waits for its first fetch, so signing in or out counts
    /// at once.
    public func canRunAutomaticRules() async -> Bool {
        guard let file = try? loadedData() else { return false }
        if file.canRunAutomaticRules { return true }
        let account = await accountStatus()
        return (try? loadedData())?.canRunAutomaticRules(account: account) ?? false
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

    /// On a new device and after some updates: finds out what the server has, so that uploads can start.
    /// Not awaited by callers: the engine must not be asked to fetch from inside its own callbacks.
    func startFirstFetch() {
        guard let engine, !isFetchingFirst else { return }
        isFetchingFirst = true
        _Concurrency.Task {
            let isFetched = await fetchEverything(engine: engine)
            isFetchingFirst = false
            guard isFetched else { return }
            if (try? loadedData())?.holdsUploads == true {
                // What arrived made the command layer add provisional records: Statuses of Projects.
                startFirstFetch()
            } else {
                await sendNow(engine: engine)
            }
        }
    }

    /// Returns whether this device now has everything the server has.
    private func fetchEverything(engine: CKSyncEngine) async -> Bool {
        if (try? loadedData())?.holdsUploads == true {
            // Without an account nothing is known about the server, so provisional records stay provisional.
            guard await accountStatus() == .available else { return false }
        }
        zoneFetchFailed = false
        do {
            try await engine.fetchChanges()
        } catch {
            logError("Could not fetch", error)
            if let problem = SyncProblem(fetchError: error) { setProblem(problem, for: .fetch) }
            scheduleRefetch(after: error)
            return false
        }
        let unfetched = engine.state.zoneIDsWithUnfetchedServerChanges
        guard !zoneFetchFailed, !unfetched.contains(CloudKitRecordMapper.zoneID) else {
            scheduleRefetch()
            return false
        }
        if (try? loadedData())?.needsRefetch == true { return await refetch(engine: engine) }
        finishFetch(engine: engine)
        return true
    }

    /// Reads all records again after an update that knows more fields. It does not go through the engine:
    /// the engine refetches only without its state, which also holds the changes it has yet to send and the
    /// account they belong to. Returns whether this device now has everything the server has.
    private func refetch(engine: CKSyncEngine) async -> Bool {
        guard !isRefetching else { return false }
        isRefetching = true
        defer { isRefetching = false }
        let fetched: [CKRecord]
        do {
            fetched = try await allServerRecords()
        } catch {
            logError("Could not fetch everything again", error)
            if let problem = SyncProblem(fetchError: error) { setProblem(problem, for: .fetch) }
            scheduleRefetch(after: error)
            return false
        }
        // Signing out meanwhile removed the data the records belong to.
        guard var updated = try? loadedData(), updated.needsRefetch else { return false }
        let queued = engine.state.pendingRecordZoneChanges.map { UploadBatch.recordID(of: $0).recordName }
        let outcome = updated.finishRefetch(fetched, queued: Set(queued))
        saveLogging(updated)
        for (recordID, error) in outcome.skipped { logError("Skipped \(recordID.recordName)", error) }
        if !outcome.skipped.isEmpty { setProblem(.unreadableRecord, for: .unreadableRecord) }
        setProblem(nil, for: .fetch)
        engine.state.add(pendingRecordZoneChanges: outcome.pending)
        report(RemoteChanges(outcome.changes, isComplete: updated.hasEverything))
        return true
    }

    /// Every record in the Tracker zone; none when there is no zone.
    private func allServerRecords() async throws -> [CKRecord] {
        var records: [CKRecord.ID: CKRecord] = [:]
        var token: CKServerChangeToken?
        var moreComing = true
        while moreComing {
            do {
                let page = try await container.privateCloudDatabase.recordZoneChanges(
                    inZoneWith: CloudKitRecordMapper.zoneID, since: token)
                for (id, result) in page.modificationResultsByID { records[id] = try result.get().record }
                for deletion in page.deletions { records[deletion.recordID] = nil }
                token = page.changeToken
                moreComing = page.moreComing
            } catch let error as CKError where error.code == .zoneNotFound {
                return []
            }
        }
        return Array(records.values)
    }

    /// Tries again later: the engine repeats only its own requests.
    private func scheduleRefetch(after error: (any Error)? = nil) {
        guard (try? loadedData())?.needsRefetch == true, !isRefetchScheduled else { return }
        isRefetchScheduled = true
        let delay = max(60, (error as? CKError)?.retryAfterSeconds ?? 0)
        _Concurrency.Task {
            try? await _Concurrency.Task.sleep(for: .seconds(delay))
            isRefetchScheduled = false
            if (try? loadedData())?.needsRefetch == true { startFirstFetch() }
        }
    }

    /// This device has everything the server has: settles the provisional records and tells the command layer.
    func finishFetch(engine: CKSyncEngine) {
        setProblem(nil, for: .fetch)
        guard var updated = try? loadedData(), !updated.needsRefetch else { return }
        var dropped: [TrackerRecordID] = []
        if updated.provisional.awaitsFetch {
            let settled = updated.finishFetch()
            dropped = settled.dropped
            saveLogging(updated)
            engine.state.add(pendingRecordZoneChanges: settled.pending)
        }
        report(RemoteChanges(dropped.map { .delete($0) }, isComplete: updated.hasEverything))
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

    /// `couldNotDetermine` also when asking failed.
    private func accountStatus() async -> CKAccountStatus {
        (try? await readAccountStatus()) ?? .couldNotDetermine
    }

    private var container: CKContainer { CKContainer(identifier: containerIdentifier) }

    private func start() throws {
        guard engine == nil else { return }
        let stored = try loadedData()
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
        if stored.holdsUploads { startFirstFetch() }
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
}

extension CloudKitTrackerStore {
    /// The CloudKit record to send for a local record: the last known server record
    /// (so the save carries its change tag) with the current values written over it.
    func ckRecord(for record: TrackerRecord) throws -> CKRecord {
        let recordID = CloudKitRecordMapper.recordID(for: record.id)
        let ckRecord = (try? loadedData())?.systemFields[recordID.recordName].flatMap(Self.record(fromSystemFields:))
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
