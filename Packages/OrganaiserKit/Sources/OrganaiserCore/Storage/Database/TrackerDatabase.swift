import Foundation

/// The Tracker data of this device in one SQLite file. A change writes the records it changed and nothing else, however
/// much data there is, and it is stored completely or not at all.
///
/// Every record is a row with its JSON. The Activity log has a table of its own, by far the largest: its entries are
/// read without unpacking the records in them (`LoggedChanges`). `lists` is for what a syncing store keeps besides.
///
/// The file is written the way SQLite recommends for apps (a write-ahead log, `-wal` next to the file). What was saved
/// survives a crash of the app; a power failure can take the last moments with it, but never damages the rest.
package final class TrackerDatabase: @unchecked Sendable {
    package let file: URL
    private let lock = NSLock()
    private var opened: SQLiteConnection?

    /// Raise it when the tables change, and bring older files up to date in `prepareTables`.
    private static let version = 1

    package init(file: URL) { self.file = file }

    /// The database that goes with a JSON file of the versions before it: the same name with another ending.
    package static func file(besides json: URL) -> URL {
        json.deletingPathExtension().appendingPathExtension("sqlite")
    }

    /// Whether anything was ever stored: a file without tables was left by an import that did not finish.
    package var hasData: Bool {
        get throws {
            try lock.withLock {
                guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return false }
                return try connection().number("PRAGMA user_version") > 0
            }
        }
    }

    /// Reads from one state of the data. Call it only when there is data.
    package func read<Result>(_ body: (TrackerRows) throws -> Result) throws -> Result {
        try lock.withLock { try body(TrackerRows(connection: connection())) }
    }

    /// Stores everything `body` does, or nothing.
    package func write<Result>(_ body: (TrackerRows) throws -> Result) throws -> Result {
        try lock.withLock {
            let connection = try connection()
            return try connection.transaction {
                try prepareTables(connection)
                return try body(TrackerRows(connection: connection))
            }
        }
    }

    /// Returns when everything that was written is on the disk itself: then a power failure cannot take it either.
    package func flush() throws {
        try lock.withLock {
            guard try connection().number("PRAGMA wal_checkpoint(TRUNCATE)") == 0 else {
                throw CocoaError(.fileWriteUnknown)
            }
        }
    }

    /// Gives back the space of what was deleted and leaves nothing of it in the file.
    package func compact() {
        lock.withLock {
            guard let opened else { return }
            // The data is as it should be either way.
            try? opened.run("VACUUM")
            _ = try? opened.number("PRAGMA wal_checkpoint(TRUNCATE)")
        }
    }

    private func connection() throws -> SQLiteConnection {
        if let opened { return opened }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let connection = try SQLiteConnection(file: file)
        guard try connection.number("PRAGMA user_version") <= Self.version else { throw NewerVersion() }
        _ = try connection.number("PRAGMA journal_mode = WAL")
        try connection.run("""
            PRAGMA synchronous = NORMAL; PRAGMA checkpoint_fullfsync = ON; PRAGMA secure_delete = ON
            """)
        opened = connection
        return connection
    }

    private func prepareTables(_ connection: SQLiteConnection) throws {
        guard try connection.number("PRAGMA user_version") < Self.version else { return }
        try connection.run("""
            CREATE TABLE records (kind TEXT NOT NULL, name TEXT NOT NULL, body BLOB NOT NULL,
                PRIMARY KEY (kind, name)) WITHOUT ROWID;
            CREATE TABLE log (id BLOB PRIMARY KEY NOT NULL, time REAL NOT NULL, actor TEXT NOT NULL,
                command TEXT NOT NULL, arguments TEXT NOT NULL, more BLOB, marks BLOB NOT NULL, changes BLOB NOT NULL);
            CREATE TABLE lists (list TEXT NOT NULL, name TEXT NOT NULL, value BLOB NOT NULL,
                PRIMARY KEY (list, name)) WITHOUT ROWID;
            PRAGMA user_version = \(Self.version);
            """)
    }

    private struct NewerVersion: LocalizedError {
        var errorDescription: String? {
            "The Tracker data was written by a newer version of Organaiser. Update the app to open it."
        }
    }
}
