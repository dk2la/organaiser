import Foundation

/// A store that keeps records in memory. Used by tests and previews.
public actor InMemoryTrackerStore: TrackerStore {
    private var records: [TrackerRecordID: TrackerRecord]
    /// When set, the next `apply` throws this error (to test storage failures).
    private var nextApplyError: (any Error)?
    private var subscribers: [UUID: AsyncStream<[TrackerChange]>.Continuation] = [:]

    public init(records: [TrackerRecord] = []) {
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

    public func remoteChanges() async -> AsyncStream<[TrackerChange]> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<[TrackerChange]>.makeStream()
        continuation.onTermination = { [weak self] _ in
            _Concurrency.Task { await self?.unsubscribe(id) }
        }
        subscribers[id] = continuation
        return stream
    }

    /// Simulates changes fetched from another device: stores them and reports them as remote changes.
    public func receiveRemote(_ changes: [TrackerChange]) {
        store(changes)
        for subscriber in subscribers.values { subscriber.yield(changes) }
    }

    /// Makes the next `apply` fail with `error`.
    public func failNextApply(with error: any Error) {
        nextApplyError = error
    }

    private func store(_ changes: [TrackerChange]) {
        for change in changes {
            switch change {
            case .save(let record): records[record.id] = record
            case .delete(let id): records[id] = nil
            }
        }
    }

    private func unsubscribe(_ id: UUID) {
        subscribers[id] = nil
    }
}
