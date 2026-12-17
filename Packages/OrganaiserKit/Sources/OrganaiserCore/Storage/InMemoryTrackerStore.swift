/// A store that keeps records in memory. Used by tests and, until CloudKit sync lands, by the apps.
public actor InMemoryTrackerStore: TrackerStore {
    private var records: [TrackerRecordID: TrackerRecord]
    /// When set, the next `apply` throws this error (to test storage failures).
    private var nextApplyError: (any Error)?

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
        for change in changes {
            switch change {
            case .save(let record): records[record.id] = record
            case .delete(let id): records[id] = nil
            }
        }
    }

    /// Makes the next `apply` fail with `error`.
    public func failNextApply(with error: any Error) {
        nextApplyError = error
    }
}
