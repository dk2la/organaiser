import CloudKit
import Foundation
import OrganaiserCore

/// Reads and writes the sync file, and brings in the file of the builds that did not sync.
///
/// It is a database: a change, and every event of the engine, writes what is different and leaves the rest alone.
/// Earlier versions rewrote one JSON file with everything each time. `url` is still that one. The first launch reads it
/// into the database and removes it: old data must not come back, or stay here after the user left the account.
struct SyncFileOnDisk {
    let url: URL
    /// Where `FileTrackerStore` keeps the Tracker data on this device. It is only read, never changed.
    let localFile: URL?
    /// Writes what is set aside (see `SyncFile+Account`); tests let it fail.
    var writeSetAside: @Sendable (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) }
    private let database: TrackerDatabase

    init(url: URL, localFile: URL?) {
        self.url = url
        self.localFile = localFile
        database = TrackerDatabase(file: TrackerDatabase.file(besides: url))
    }

    /// The sync file, with the records of the local file imported and saved if that was not done before.
    /// A local file that cannot be read is reported and tried again at the next launch.
    func load() throws -> (file: SyncFile, importProblem: SyncProblem?) {
        var file = try storedFile() ?? importJSON() ?? SyncFile()
        guard let localFile, !file.hasImportedLocalFile else { return (file, nil) }
        let records: [TrackerRecord]?
        do {
            records = try FileTrackerStore.records(in: localFile)
        } catch {
            return (file, .localFileImport(localFile, error))
        }
        file.importLocalFile(records ?? [])
        // Without a local file there is nothing to lose: the mark is saved with the first change.
        if records != nil { try save(&file) }
        return (file, nil)
    }

    func save(_ file: SyncFile) throws {
        var file = file
        try save(&file)
    }

    /// Writes what changed since `file` was read or saved.
    func save(_ file: inout SyncFile) throws {
        let stamp = UUID().uuidString
        try database.write { rows in
            // Only then the rest is what this file was made from.
            let last = try rows.value(Row.stamp, in: List.state)
            let isNext = last != nil && last == file.saved.map { Data($0.stamp.utf8) }
            try write(file.records, isNext: isNext, removeAll: rows.deleteAllRecords) { id, record in
                if let record { try rows.save(record) } else { try rows.delete(id) }
            }
            try write(file.systemFields, isNext: isNext) { try rows.removeAll(in: List.systemFields) } set: {
                try rows.set($0, in: List.systemFields, to: $1)
            }
            try write(file.unsent, isNext: isNext) { try rows.removeAll(in: List.unsent) } set: {
                try rows.set(Self.name(of: $0), in: List.unsent, to: $1.map { Data([$0 ? 1 : 0]) })
            }
            if !isNext || !file.isEngineStateSaved {
                try rows.set(Row.engineState, in: List.state, to: file.engineState.map(JSONEncoder().encode))
            }
            let details = file.details
            if !isNext || file.saved?.details != details {
                try rows.set(Row.details, in: List.state, to: JSONEncoder().encode(details))
            }
            try rows.set(Row.stamp, in: List.state, to: Data(stamp.utf8))
        }
        // Nothing of an account that was left stays in unused parts of the file.
        if file.saved != nil, file.records.changed == nil { database.compact() }
        file.markSaved(as: stamp)
    }

    private func write<Key, Value>(
        _ values: TrackedValues<Key, Value>, isNext: Bool, removeAll: () throws -> Void,
        set: (Key, Value?) throws -> Void
    ) throws {
        if isNext, let changed = values.changed {
            for key in changed { try set(key, values[key]) }
        } else {
            try removeAll()
            for (key, value) in values { try set(key, value) }
        }
    }

    // MARK: Reading

    /// The names of the lists and rows in the database.
    private enum List {
        static let systemFields = "systemFields", unsent = "unsent", state = "state"
    }

    private enum Row {
        static let engineState = "engineState", details = "details", stamp = "stamp"
    }

    private func storedFile() throws -> SyncFile? {
        guard try database.hasData else { return nil }
        return try database.read { rows in
            guard let details = try rows.value(Row.details, in: List.state),
                  let stamp = try rows.value(Row.stamp, in: List.state) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let unsent = try rows.values(in: List.unsent).compactMap { name, value in
                Self.id(named: name).map { ($0, value == Data([1])) }
            }
            return SyncFile(
                records: Dictionary(uniqueKeysWithValues: try rows.allRecords().map { ($0.id, $0) }),
                systemFields: Dictionary(uniqueKeysWithValues: try rows.values(in: List.systemFields).map { ($0, $1) }),
                unsent: Dictionary(uniqueKeysWithValues: unsent),
                engineState: try rows.value(Row.engineState, in: List.state).map {
                    try JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: $0)
                },
                details: try JSONDecoder().decode(SyncFile.Details.self, from: details),
                stamp: String(bytes: stamp, encoding: .utf8) ?? "")
        }
    }

    /// The file of an earlier version, which is in the database when this returns. It is removed only once the database
    /// is on the disk and says the same: it can have changes that iCloud has yet to get.
    private func importJSON() throws -> SyncFile? {
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return nil }
        var file = try JSONDecoder().decode(SyncFile.self, from: Data(contentsOf: url))
        try save(&file)
        if (try? database.flush()) != nil, let stored = try storedFile(), stored.records == file.records,
           stored.systemFields == file.systemFields, stored.unsent == file.unsent, stored.details == file.details {
            try? FileManager.default.removeItem(at: url)
        }
        return file
    }

    /// As the record is called in iCloud.
    private static func name(of id: TrackerRecordID) -> String { CloudKitRecordMapper.recordID(for: id).recordName }

    private static func id(named name: String) -> TrackerRecordID? {
        CloudKitRecordMapper.trackerRecordID(for: CKRecord.ID(recordName: name, zoneID: CloudKitRecordMapper.zoneID))
    }
}
