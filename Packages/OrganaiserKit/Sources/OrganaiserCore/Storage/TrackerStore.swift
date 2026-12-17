/// The storage boundary for Tracker data (ADR 0001). The command layer depends only on this;
/// CloudKit (or a later own backend) lives behind it in an adapter.
public protocol TrackerStore: Sendable {
    /// Every stored record.
    func load() async throws -> [TrackerRecord]
    /// Persists the changes of one command atomically, in order.
    func apply(_ changes: [TrackerChange]) async throws
    /// Changes that arrive from elsewhere (another device through iCloud), already stored.
    /// The command layer subscribes once, before its first `load()`, and merges them into its data.
    func remoteChanges() async -> AsyncStream<[TrackerChange]>
}
