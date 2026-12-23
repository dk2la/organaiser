import CloudKit
import Foundation
import OrganaiserCore

/// Converts Tracker records to CloudKit records and back.
///
/// Every kind of record has a CloudKit record type and a list of fields. A domain value is
/// encoded with its `Codable` conformance and each top-level property becomes one field,
/// so the data stays readable in CloudKit Console.
///
/// To store a new property (e.g. `Task.plannedDate`), add one `Field` to its schema below; a test
/// fails while a property has no field. To store a new kind of record, add a `TrackerRecord.Kind`
/// case to `schema(for:)` and to `encode`/`decode`. Production schema changes must be
/// additive: never rename or remove a field, and new properties must be optional. A field the app
/// no longer writes becomes `readOnly`. Devices that fetched records before they knew a field or a record
/// type fetch everything once more after the update, by themselves (`SyncFile+Refetch`).
enum CloudKitRecordMapper {
    /// All Tracker records live in one custom zone of the private database.
    static let zoneID = CKRecordZone.ID(zoneName: "Tracker")

    enum MappingError: Error, LocalizedError {
        case unknownRecordType(String)
        case undeclaredField(kind: TrackerRecordID.Kind, field: String)
        case invalidField(recordType: String, field: String)

        var errorDescription: String? {
            switch self {
            case .unknownRecordType(let type): "Unknown CloudKit record type \(type)."
            case .undeclaredField(let kind, let field): "The \(kind) field \(field) has no CloudKit mapping."
            case .invalidField(let type, let field): "The \(type) field \(field) has an unexpected value."
            }
        }
    }

    // MARK: Schema

    enum FieldKind { case string, int, bool, date, json }

    struct Field {
        let name: String
        let kind: FieldKind
        /// Whether only earlier versions wrote the field: it is read, and the server's value stays as it is.
        var isReadOnly = false

        var readOnly: Field { Field(name: name, kind: kind, isReadOnly: true) }

        static func string(_ name: String) -> Field { Field(name: name, kind: .string) }
        static func int(_ name: String) -> Field { Field(name: name, kind: .int) }
        /// A Bool, stored as a CloudKit Int64 (0 or 1).
        static func bool(_ name: String) -> Field { Field(name: name, kind: .bool) }
        static func date(_ name: String) -> Field { Field(name: name, kind: .date) }
        /// A nested value (array or object), stored as a JSON string.
        static func json(_ name: String) -> Field { Field(name: name, kind: .json) }
    }

    struct Schema {
        let recordType: String
        let fields: [Field]
    }

    static func schema(for kind: TrackerRecordID.Kind) -> Schema {
        switch kind {
        case .status:
            Schema(recordType: "Status", fields: [
                .string("id"), .string("name"), .int("position"), .string("category"), .string("projectID"),
                // Written by earlier versions; a Status without a category gets it from this.
                .string("role").readOnly
            ])
        case .task:
            Schema(recordType: "Task", fields: [
                .string("id"), .json("key"), .string("title"), .string("statusID"), .date("createdAt"),
                .date("doneAt"), .date("canceledAt"), .string("projectID"), .string("description"),
                .string("priority"), .string("deadline"), .string("plannedDate"), .json("aliases"), .json("checklist"),
                .json("eventLinks"), .date("deletedAt"), .bool("deletedWithProject"), .string("noteID"),
                .string("manualOrder"), .json("labelIDs"), .string("agent")
            ])
        case .project:
            Schema(recordType: "Project", fields: [
                .string("id"), .string("name"), .string("key"), .date("createdAt"), .date("deletedAt")
            ])
        case .note:
            Schema(recordType: "Note", fields: [
                .string("id"), .string("title"), .string("body"), .string("projectID"), .date("createdAt"),
                .date("updatedAt"), .date("deletedAt"), .bool("deletedWithProject")
            ])
        case .label:
            Schema(recordType: "Label", fields: [
                .string("id"), .string("name"), .string("color"), .string("projectID"), .date("createdAt"),
                .string("mergedInto")
            ])
        case .comment:
            Schema(recordType: "Comment", fields: [
                .string("id"), .string("taskID"), .string("text"), .json("actor"), .date("createdAt"),
                .date("editedAt")
            ])
        case .taskKeyCounter:
            Schema(recordType: "TaskKeyCounter", fields: [.string("prefix"), .int("lastNumber")])
        case .activityEntry:
            Schema(recordType: "ActivityEntry", fields: [
                .string("id"), .date("time"), .json("actor"), .string("commandName"),
                .string("arguments"), .json("changes"), .json("eventChanges"),
                .json("relatedTasks")
            ])
        case .capture:
            Schema(recordType: "Capture", fields: [
                .string("id"), .string("transcript"), .date("createdAt"), .json("status"), .json("proposals"),
                .json("rejectedCalls"), .string("noteID")
            ])
        case .connectedAgent:
            Schema(recordType: "ConnectedAgent", fields: [.string("id"), .string("name"), .date("connectedAt")])
        }
    }

    /// Every record type and field this version knows, e.g. `Task.title`. The sync file keeps them to notice
    /// that a later version knows more (`SyncFile.needsRefetch`).
    static let knownFields = Set(TrackerRecordID.Kind.allCases.flatMap { kind in
        let schema = schema(for: kind)
        return schema.fields.map { "\(schema.recordType).\($0.name)" }
    })

    private static func encode(_ record: TrackerRecord) throws -> Data {
        let encoder = JSONEncoder()
        switch record {
        case .status(let value): return try encoder.encode(value)
        case .task(let value): return try encoder.encode(value)
        case .project(let value): return try encoder.encode(value)
        case .note(let value): return try encoder.encode(value)
        case .label(let value): return try encoder.encode(value)
        case .comment(let value): return try encoder.encode(value)
        case .taskKeyCounter(let value): return try encoder.encode(value)
        case .activityEntry(let value): return try encoder.encode(value)
        case .capture(let value): return try encoder.encode(value)
        case .connectedAgent(let value): return try encoder.encode(value)
        }
    }

    private static func decode(_ kind: TrackerRecordID.Kind, from data: Data) throws -> TrackerRecord {
        let decoder = JSONDecoder()
        switch kind {
        case .status: return .status(try decoder.decode(Status.self, from: data))
        case .task: return .task(try decoder.decode(Task.self, from: data))
        case .project: return .project(try decoder.decode(Project.self, from: data))
        case .note: return .note(try decoder.decode(Note.self, from: data))
        case .label: return .label(try decoder.decode(TaskLabel.self, from: data))
        case .comment: return .comment(try decoder.decode(Comment.self, from: data))
        case .taskKeyCounter: return .taskKeyCounter(try decoder.decode(TaskKeyCounter.self, from: data))
        case .activityEntry: return .activityEntry(try decoder.decode(ActivityEntry.self, from: data))
        case .capture: return .capture(try decoder.decode(Capture.self, from: data))
        case .connectedAgent: return .connectedAgent(try decoder.decode(ConnectedAgent.self, from: data))
        }
    }

    // MARK: Record IDs

    /// The CloudKit record name is `<kind>.<name>`, e.g. `task.6F9619FF-…` or `taskKeyCounter.ORG`.
    static func recordID(for id: TrackerRecordID) -> CKRecord.ID {
        CKRecord.ID(recordName: "\(id.kind.rawValue).\(id.name)", zoneID: zoneID)
    }

    static func trackerRecordID(for recordID: CKRecord.ID) -> TrackerRecordID? {
        let parts = recordID.recordName.split(separator: ".", maxSplits: 1)
        guard parts.count == 2, let kind = TrackerRecordID.Kind(rawValue: String(parts[0])) else { return nil }
        return TrackerRecordID(kind: kind, name: String(parts[1]))
    }

    // MARK: Records

    /// A new CloudKit record holding `record`.
    static func makeCKRecord(for record: TrackerRecord) throws -> CKRecord {
        let ckRecord = CKRecord(recordType: schema(for: record.id.kind).recordType, recordID: recordID(for: record.id))
        try write(record, into: ckRecord)
        return ckRecord
    }

    /// Writes the known fields of `record` into `ckRecord`. Fields this version does not know
    /// (written by a newer version of the app) are left as they are.
    static func write(_ record: TrackerRecord, into ckRecord: CKRecord) throws {
        let kind = record.id.kind
        let recordSchema = schema(for: kind)
        let object = try object(of: record)
        let written = recordSchema.fields.filter { !$0.isReadOnly }
        let declared = Set(written.map(\.name))
        if let undeclared = object.keys.sorted().first(where: { !declared.contains($0) }) {
            throw MappingError.undeclaredField(kind: kind, field: undeclared)
        }
        for field in written {
            ckRecord[field.name] = try ckValue(object[field.name], as: field, recordType: recordSchema.recordType)
        }
    }

    /// The Tracker record a CloudKit record holds.
    static func trackerRecord(from ckRecord: CKRecord) throws -> TrackerRecord {
        let kinds = TrackerRecordID.Kind.allCases
        guard let kind = kinds.first(where: { schema(for: $0).recordType == ckRecord.recordType }) else {
            throw MappingError.unknownRecordType(ckRecord.recordType)
        }
        let recordSchema = schema(for: kind)
        var object: [String: Any] = [:]
        for field in recordSchema.fields {
            object[field.name] = try jsonValue(ckRecord[field.name], as: field, recordType: recordSchema.recordType)
        }
        return try decode(kind, from: JSONSerialization.data(withJSONObject: object))
    }

    /// `local` with the server's values in the fields this device did not know when it stored the record,
    /// unless the user changed them here since: then they differ from `base`.
    static func merge(
        _ local: TrackerRecord, base: TrackerRecord, server: TrackerRecord, unlessKnown known: Set<String>
    ) throws -> TrackerRecord {
        let schema = schema(for: local.id.kind)
        let new = schema.fields.filter { !$0.isReadOnly && !known.contains("\(schema.recordType).\($0.name)") }
        guard !new.isEmpty else { return local }
        var merged = try object(of: local)
        let (before, theirs) = (try object(of: base), try object(of: server))
        for name in new.map(\.name) where merged[name] as? NSObject == before[name] as? NSObject {
            merged[name] = theirs[name]
        }
        return try decode(local.id.kind, from: JSONSerialization.data(withJSONObject: merged))
    }

    private static func object(of record: TrackerRecord) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: try encode(record)) as? [String: Any] ?? [:]
    }

    // MARK: Field values

    private static func ckValue(_ value: Any?, as field: Field, recordType: String) throws -> (any CKRecordValue)? {
        guard let value, !(value is NSNull) else { return nil }
        let invalid = MappingError.invalidField(recordType: recordType, field: field.name)
        switch field.kind {
        case .string:
            guard let string = value as? String else { throw invalid }
            return string as NSString
        case .int, .bool:
            guard let number = value as? NSNumber else { throw invalid }
            let int64 = field.kind == .bool ? Int64(number.boolValue ? 1 : 0) : number.int64Value
            return NSNumber(value: int64)
        case .date:
            // JSONEncoder's default date strategy: seconds since the reference date.
            guard let number = value as? NSNumber else { throw invalid }
            return Date(timeIntervalSinceReferenceDate: number.doubleValue) as NSDate
        case .json:
            let data = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed])
            guard let string = String(bytes: data, encoding: .utf8) else { throw invalid }
            return string as NSString
        }
    }

    private static func jsonValue(_ value: (any CKRecordValue)?, as field: Field, recordType: String) throws -> Any? {
        guard let value else { return nil }
        let invalid = MappingError.invalidField(recordType: recordType, field: field.name)
        switch field.kind {
        case .string:
            guard let string = value as? String else { throw invalid }
            return string
        case .int, .bool:
            guard let number = value as? NSNumber else { throw invalid }
            return field.kind == .bool ? number.int64Value != 0 : number
        case .date:
            guard let date = value as? Date else { throw invalid }
            return date.timeIntervalSinceReferenceDate
        case .json:
            guard let string = value as? String else { throw invalid }
            return try JSONSerialization.jsonObject(with: Data(string.utf8), options: .fragmentsAllowed)
        }
    }
}
