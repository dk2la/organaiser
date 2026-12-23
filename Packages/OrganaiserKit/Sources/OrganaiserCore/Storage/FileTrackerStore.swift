import Foundation

/// Keeps Tracker data in one JSON file on this device, without sync.
/// The apps use it when CloudKit is not available (unsigned development builds).
public actor FileTrackerStore: TrackerStore {
    private let file: URL
    private var records: [TrackerRecordID: TrackerRecord]?

    public init(file: URL) {
        self.file = file
    }

    public func load() async throws -> [TrackerRecord] {
        Array(try loadedRecords().values)
    }

    public func apply(_ changes: [TrackerChange]) async throws {
        var updated = try loadedRecords()
        for change in changes {
            switch change {
            case .save(let record): updated[record.id] = record
            case .saveProvisional(let record): updated[record.id] = updated[record.id] ?? record
            case .delete(let id): updated[id] = nil
            }
        }
        try write(Array(updated.values))
        records = updated
    }

    /// Nothing arrives from elsewhere: this store does not sync.
    public func remoteChanges() async -> AsyncStream<RemoteChanges> {
        AsyncStream { _ in }
    }

    /// The records in a file this store wrote; nil when there is no file.
    public static func records(in file: URL) throws -> [TrackerRecord]? {
        guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return nil }
        return try JSONDecoder().decode([TrackerRecord].self, from: Data(contentsOf: file))
    }

    private func loadedRecords() throws -> [TrackerRecordID: TrackerRecord] {
        if let records { return records }
        var loaded: [TrackerRecordID: TrackerRecord] = [:]
        for record in try Self.records(in: file) ?? [] { loaded[record.id] = record }
        records = loaded
        return loaded
    }

    private func write(_ records: [TrackerRecord]) throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(records).write(to: file, options: .atomic)
    }
}
