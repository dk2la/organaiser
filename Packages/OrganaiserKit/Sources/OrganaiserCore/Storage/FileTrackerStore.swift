import Foundation

/// Keeps Tracker data in a file on this device, without sync.
/// The apps use it when CloudKit is not available (unsigned development builds).
///
/// Earlier versions rewrote one JSON file with everything at every change. `file` is still that one: when there is no
/// database beside it yet, the first launch reads it into one and leaves it as it is.
public actor FileTrackerStore: TrackerStore {
    private let file: URL
    private let database: TrackerDatabase
    /// Whether the JSON file was read, if there is one.
    private var isImported = false

    public init(file: URL) {
        self.file = file
        database = TrackerDatabase(file: TrackerDatabase.file(besides: file))
    }

    public func load() async throws -> [TrackerRecord] {
        try importJSON()
        return try database.hasData ? database.read { try $0.allRecords() } : []
    }

    public func apply(_ changes: [TrackerChange]) async throws {
        try importJSON()
        try database.write { rows in
            for change in changes {
                switch change {
                case .save(let record): try rows.save(record)
                case .saveProvisional(let record): try rows.saveIfNew(record)
                case .delete(let id): try rows.delete(id)
                }
            }
        }
    }

    /// Nothing arrives from elsewhere: this store does not sync.
    public func remoteChanges() async -> AsyncStream<RemoteChanges> {
        AsyncStream { _ in }
    }

    /// The records this store, or a version of it that wrote JSON, keeps for `file`; nil when there are none.
    public static func records(in file: URL) throws -> [TrackerRecord]? {
        let database = TrackerDatabase(file: TrackerDatabase.file(besides: file))
        return try database.hasData ? database.read { try $0.allRecords() } : recordsInJSON(file)
    }

    private static func recordsInJSON(_ file: URL) throws -> [TrackerRecord]? {
        guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return nil }
        return try JSONDecoder().decode([TrackerRecord].self, from: Data(contentsOf: file))
    }

    private func importJSON() throws {
        guard !isImported else { return }
        if try !database.hasData, let records = try Self.recordsInJSON(file) {
            try database.write { rows in
                for record in records { try rows.save(record) }
            }
        }
        isImported = true
    }
}
