import Foundation

/// A store that keeps records in memory. Used by tests and previews.
/// It follows the same rules for provisional records as the CloudKit adapter.
public actor InMemoryTrackerStore: TrackerStore {
    private var records: [TrackerRecordID: TrackerRecord]
    private var provisional = ProvisionalRecords()
    /// What `receiveRemote` brought: the records that are on the simulated server.
    private var onServer: Set<TrackerRecordID> = []
    /// When set, the next `apply` throws this error (to test storage failures).
    private var nextApplyError: (any Error)?
    private var subscribers: [UUID: AsyncStream<RemoteChanges>.Continuation] = [:]

    private let isSyncing: Bool

    /// `isSyncing` makes it wait for the first `receiveRemote` before the app changes data by a rule.
    public init(records: [TrackerRecord] = [], isSyncing: Bool = false) {
        self.isSyncing = isSyncing
        self.records = Dictionary(records.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
    }

    public func load() async throws -> [TrackerRecord] {
        Array(records.values)
    }

    public func apply(_ changes: [TrackerChange]) async throws {
        if let error = nextApplyError {
            nextApplyError = nil
            throw error
        }
        store(changes)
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

    public func canRunAutomaticRules() async -> Bool { !isSyncing || !provisional.awaitsFirstFetch }

    /// Simulates changes fetched from another device: stores them and reports them as remote changes.
    /// `isComplete` is false while more batches of the same fetch follow.
    public func receiveRemote(_ changes: [TrackerChange], isComplete: Bool = true) {
        var reported = changes
        for change in changes {
            switch change {
            case .save(let record), .saveProvisional(let record):
                records[record.id] = record
                provisional.serverHas(record.id)
                onServer.insert(record.id)
            case .delete(let id):
                records[id] = nil
                provisional.serverHas(id)
                onServer.remove(id)
            }
        }
        if isComplete {
            let settled = provisional.settle(records: records, onServer: onServer)
            for id in settled.dropped { records[id] = nil }
            reported += settled.dropped.map { .delete($0) }
        }
        for subscriber in subscribers.values { subscriber.yield(RemoteChanges(reported, isComplete: isComplete)) }
    }

    /// The records this device would send to the server: all except provisional ones.
    public func recordsToUpload() -> [TrackerRecord] {
        records.values.filter { !provisional.contains($0.id) || !provisional.awaitsFetch }
    }

    /// Makes the next `apply` fail with `error`.
    public func failNextApply(with error: any Error) {
        nextApplyError = error
    }

    private func store(_ changes: [TrackerChange]) {
        for change in changes {
            switch change {
            case .save(let record):
                records[record.id] = record
                provisional.saved(record.id)
            case .saveProvisional(let record):
                guard records[record.id] == nil else { continue }
                records[record.id] = record
                provisional.add(record.id)
            case .delete(let id):
                records[id] = nil
            }
        }
    }

    private func unsubscribe(_ id: UUID) {
        subscribers[id] = nil
    }
}
