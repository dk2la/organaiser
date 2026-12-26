import Foundation

/// The rows of a `TrackerDatabase`, inside `read` or `write`.
package struct TrackerRows {
    let connection: SQLiteConnection

    // MARK: Records

    package func save(_ record: TrackerRecord) throws { try insert(record, orElse: "REPLACE") }

    /// Leaves a record with the same id as it is.
    package func saveIfNew(_ record: TrackerRecord) throws { try insert(record, orElse: "IGNORE") }

    private func insert(_ record: TrackerRecord, orElse conflict: String) throws {
        if case .activityEntry(let entry) = record { return try insert(entry, orElse: conflict) }
        let id = record.id
        try connection.statement("INSERT OR \(conflict) INTO records VALUES (?, ?, ?)")
            .bind(id.kind.rawValue, at: 1).bind(id.name, at: 2).bind(JSONEncoder().encode(record), at: 3).run()
    }

    private func insert(_ entry: ActivityEntry, orElse conflict: String) throws {
        let changes = try entry.logged.packed()
        let more = EntryDetails(entry)
        try connection.statement("INSERT OR \(conflict) INTO log VALUES (?, ?, ?, ?, ?, ?, ?, ?)")
            .bind(entry.id, at: 1).bind(entry.time.timeIntervalSinceReferenceDate, at: 2)
            .bind(String(bytes: JSONEncoder().encode(entry.actor), encoding: .utf8) ?? "", at: 3)
            .bind(entry.commandName, at: 4).bind(entry.arguments, at: 5)
            .bind(more.isEmpty ? nil : JSONEncoder().encode(more), at: 6)
            .bind(changes.marks.stored, at: 7).bind(changes.data, at: 8).run()
    }

    package func delete(_ id: TrackerRecordID) throws {
        if id.kind == .activityEntry {
            guard let entry = UUID(uuidString: id.name) else { return }
            try connection.statement("DELETE FROM log WHERE id = ?").bind(entry, at: 1).run()
        } else {
            try connection.statement("DELETE FROM records WHERE kind = ? AND name = ?")
                .bind(id.kind.rawValue, at: 1).bind(id.name, at: 2).run()
        }
    }

    package func deleteAllRecords() throws {
        try connection.run("DELETE FROM records; DELETE FROM log")
    }

    package func allRecords() throws -> [TrackerRecord] {
        let rows = try connection.statement("SELECT body FROM records")
        defer { rows.reset() }
        var bodies: [Data] = []
        while try rows.step() { bodies.append(rows.data(0) ?? Data()) }
        return try Self.records(in: bodies) + entries()
    }

    /// Decodes the JSON of many records on all processor cores.
    private static func records(in bodies: [Data]) throws -> [TrackerRecord] {
        let size = 100
        let parts = stride(from: 0, to: bodies.count, by: size).map { bodies[$0..<min($0 + size, bodies.count)] }
        let results = Results<[TrackerRecord]>(count: parts.count)
        DispatchQueue.concurrentPerform(iterations: parts.count) { index in
            results.set(index, to: Result {
                // One JSON list for all of them takes less time than a decoder for each.
                var json = Data("[".utf8)
                for body in parts[index] {
                    if json.count > 1 { json.append(UInt8(ascii: ",")) }
                    json.append(body)
                }
                json.append(UInt8(ascii: "]"))
                return try JSONDecoder().decode([TrackerRecord].self, from: json)
            })
        }
        return try results.all().flatMap(\.self)
    }

    /// Oldest first.
    private func entries() throws -> [TrackerRecord] {
        let rows = try connection.statement(
            "SELECT id, time, actor, command, arguments, more, marks, changes FROM log ORDER BY time")
        defer { rows.reset() }
        var entries: [TrackerRecord] = []
        // The same few in thousands of entries.
        var actors: [String: Actor] = [:]
        while try rows.step() {
            let text = rows.text(2)
            let actor = try actors[text] ?? JSONDecoder().decode(Actor.self, from: Data(text.utf8))
            actors[text] = actor
            let more = try rows.data(5).map { try JSONDecoder().decode(EntryDetails.self, from: $0) }
            guard let id = rows.uuid(0),
                  let marks = (rows.data(6) ?? Data()).withUnsafeBytes([ChangeMark].init(stored:)) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            entries.append(.activityEntry(ActivityEntry(
                id: id, time: Date(timeIntervalSinceReferenceDate: rows.double(1)), actor: actor,
                commandName: rows.text(3), arguments: rows.text(4),
                logged: LoggedChanges(PackedChanges(marks: marks, data: rows.data(7) ?? Data())),
                eventChanges: more?.eventChanges ?? [], relatedTasks: more?.relatedTasks)))
        }
        return entries
    }

    // MARK: Lists

    package func values(in list: String) throws -> [(name: String, value: Data)] {
        let rows = try connection.statement("SELECT name, value FROM lists WHERE list = ?").bind(list, at: 1)
        defer { rows.reset() }
        var values: [(name: String, value: Data)] = []
        while try rows.step() { values.append((rows.text(0), rows.data(1) ?? Data())) }
        return values
    }

    package func value(_ name: String, in list: String) throws -> Data? {
        let rows = try connection.statement("SELECT value FROM lists WHERE list = ? AND name = ?")
            .bind(list, at: 1).bind(name, at: 2)
        defer { rows.reset() }
        return try rows.step() ? rows.data(0) : nil
    }

    /// nil removes the value.
    package func set(_ name: String, in list: String, to value: Data?) throws {
        guard let value else {
            return try connection.statement("DELETE FROM lists WHERE list = ? AND name = ?")
                .bind(list, at: 1).bind(name, at: 2).run()
        }
        try connection.statement("INSERT OR REPLACE INTO lists VALUES (?, ?, ?)")
            .bind(list, at: 1).bind(name, at: 2).bind(value, at: 3).run()
    }

    package func removeAll(in list: String) throws {
        try connection.statement("DELETE FROM lists WHERE list = ?").bind(list, at: 1).run()
    }
}

/// What few entries of the Activity log have.
private struct EntryDetails: Codable {
    var eventChanges: [EventChange]?
    var relatedTasks: [RelatedTask]?

    var isEmpty: Bool { eventChanges == nil && relatedTasks == nil }

    init(_ entry: ActivityEntry) {
        eventChanges = entry.eventChanges.isEmpty ? nil : entry.eventChanges
        relatedTasks = entry.relatedTasks
    }
}

/// What parallel work brought, each part in its place.
private final class Results<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Result<Value, any Error>?]

    init(count: Int) { values = Array(repeating: nil, count: count) }

    func set(_ index: Int, to value: Result<Value, any Error>) { lock.withLock { values[index] = value } }

    func all() throws -> [Value] { try values.compactMap { try $0?.get() } }
}
