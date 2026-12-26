import Foundation
import SQLite3

/// An open SQLite file, with the little of SQLite that the Tracker needs. Not thread safe: `TrackerDatabase` guards it.
final class SQLiteConnection {
    private let handle: OpaquePointer
    /// Prepared once and used again: preparing takes longer than running them.
    private var statements: [String: SQLiteStatement] = [:]

    init(file: URL) throws {
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX
        let code = sqlite3_open_v2(file.path(percentEncoded: false), &handle, flags, nil)
        guard code == SQLITE_OK, let handle else {
            let error = SQLiteError(code: code, handle: handle)
            sqlite3_close_v2(handle)
            throw error
        }
        self.handle = handle
        sqlite3_busy_timeout(handle, 5_000)
    }

    deinit {
        statements = [:]
        sqlite3_close_v2(handle)
    }

    func run(_ sql: String) throws {
        let code = sqlite3_exec(handle, sql, nil, nil, nil)
        guard code == SQLITE_OK else { throw SQLiteError(code: code, handle: handle) }
    }

    func statement(_ sql: String) throws -> SQLiteStatement {
        if let statement = statements[sql] {
            statement.reset()
            return statement
        }
        let statement = try SQLiteStatement(sql, handle: handle)
        statements[sql] = statement
        return statement
    }

    func number(_ sql: String) throws -> Int {
        let statement = try statement(sql)
        defer { statement.reset() }
        return try statement.step() ? statement.int(0) : 0
    }

    /// Runs `body` as one transaction: all of it is stored, or nothing.
    func transaction<Result>(_ body: () throws -> Result) throws -> Result {
        try run("BEGIN IMMEDIATE")
        do {
            let result = try body()
            try run("COMMIT")
            return result
        } catch {
            try? run("ROLLBACK")
            throw error
        }
    }
}

final class SQLiteStatement {
    private let statement: OpaquePointer
    private let handle: OpaquePointer

    fileprivate init(_ sql: String, handle: OpaquePointer) throws {
        var statement: OpaquePointer?
        let code = sqlite3_prepare_v3(handle, sql, -1, UInt32(SQLITE_PREPARE_PERSISTENT), &statement, nil)
        guard code == SQLITE_OK, let statement else { throw SQLiteError(code: code, handle: handle) }
        self.statement = statement
        self.handle = handle
    }

    deinit { sqlite3_finalize(statement) }

    // MARK: Values to use, from 1

    /// SQLite copies the value.
    private static let copied = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    @discardableResult
    func bind(_ text: String, at index: Int32) -> Self {
        // With its length: a text can have a zero in it.
        sqlite3_bind_text(statement, index, text, Int32(text.utf8.count), Self.copied)
        return self
    }

    @discardableResult
    func bind(_ number: Double, at index: Int32) -> Self {
        sqlite3_bind_double(statement, index, number)
        return self
    }

    @discardableResult
    func bind(_ data: Data?, at index: Int32) -> Self {
        guard let data else {
            sqlite3_bind_null(statement, index)
            return self
        }
        // An empty buffer has no address, which SQLite would take for NULL.
        if data.isEmpty {
            sqlite3_bind_zeroblob(statement, index, 0)
        } else {
            data.withUnsafeBytes {
                _ = sqlite3_bind_blob(statement, index, $0.baseAddress, Int32($0.count), Self.copied)
            }
        }
        return self
    }

    @discardableResult
    func bind(_ id: UUID, at index: Int32) -> Self {
        withUnsafeBytes(of: id.uuid) {
            _ = sqlite3_bind_blob(statement, index, $0.baseAddress, Int32($0.count), Self.copied)
        }
        return self
    }

    // MARK: Running

    /// Whether there is a row to read.
    func step() throws -> Bool {
        switch sqlite3_step(statement) {
        case SQLITE_ROW: return true
        case SQLITE_DONE: return false
        case let code: throw SQLiteError(code: code, handle: handle)
        }
    }

    /// For a statement without a result.
    func run() throws {
        defer { reset() }
        _ = try step()
    }

    func reset() { sqlite3_reset(statement) }

    // MARK: Values of the row, from 0

    func int(_ column: Int32) -> Int { Int(sqlite3_column_int64(statement, column)) }

    func double(_ column: Int32) -> Double { sqlite3_column_double(statement, column) }

    func text(_ column: Int32) -> String {
        guard let bytes = sqlite3_column_text(statement, column) else { return "" }
        let count = Int(sqlite3_column_bytes(statement, column))
        return String(bytes: UnsafeBufferPointer(start: bytes, count: count), encoding: .utf8) ?? ""
    }

    func data(_ column: Int32) -> Data? {
        guard sqlite3_column_type(statement, column) != SQLITE_NULL else { return nil }
        let count = Int(sqlite3_column_bytes(statement, column))
        guard count > 0, let bytes = sqlite3_column_blob(statement, column) else { return Data() }
        return Data(bytes: bytes, count: count)
    }

    func uuid(_ column: Int32) -> UUID? {
        guard sqlite3_column_bytes(statement, column) == MemoryLayout<uuid_t>.size,
              let bytes = sqlite3_column_blob(statement, column) else { return nil }
        return UUID(uuid: bytes.loadUnaligned(as: uuid_t.self))
    }
}

struct SQLiteError: LocalizedError {
    let code: Int32
    private let message: String

    init(code: Int32, handle: OpaquePointer?) {
        self.code = code
        message = String(cString: handle.map { sqlite3_errmsg($0) } ?? sqlite3_errstr(code))
    }

    var errorDescription: String? { "The Tracker's database reports: \(message)." }
}
