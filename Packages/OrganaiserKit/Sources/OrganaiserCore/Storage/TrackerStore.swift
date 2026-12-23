/// The storage boundary for Tracker data. The command layer depends only on this;
/// CloudKit (or a later own backend) lives behind it in an adapter.
public protocol TrackerStore: Sendable {
    /// Every stored record.
    func load() async throws -> [TrackerRecord]
    /// Persists the changes of one command atomically, in order.
    func apply(_ changes: [TrackerChange]) async throws
    /// Changes that arrive from elsewhere (another device through iCloud), already stored.
    /// The command layer subscribes once, before its first `load()`, and merges them into its data.
    func remoteChanges() async -> AsyncStream<RemoteChanges>
    /// Whether this device once had everything the server has. Until then nothing may be concluded from what is missing
    /// here, so what other services report waits.
    var isComplete: Bool { get async }
}

extension TrackerStore {
    /// A store without a server has everything.
    public var isComplete: Bool { get async { true } }
}

/// Changes that arrived from elsewhere, as the store reports them.
public struct RemoteChanges: Hashable, Sendable {
    public var changes: [TrackerChange]
    /// Whether this device now has everything the server has. While it is false more changes follow, so a
    /// reference to a missing record (a Task's Status) does not mean that the record was deleted.
    public var isComplete: Bool

    public init(_ changes: [TrackerChange], isComplete: Bool) {
        self.changes = changes
        self.isComplete = isComplete
    }
}
