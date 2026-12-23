import CloudKit
@testable import OrganaiserCloudKit
import OrganaiserCore

/// The Tracker zone on the server, which hands out what changed since a device last asked.
actor ICloud {
    struct News {
        let saved: [CKRecord]
        let deleted: [CKRecord.ID]
        let seen: Int
    }

    private var changes: [(id: CKRecord.ID, record: CKRecord?)] = []

    var records: [CKRecord.ID: CKRecord] {
        Dictionary(changes.map { ($0.id, $0.record) }, uniquingKeysWith: { $1 }).compactMapValues(\.self)
    }

    func save(_ record: CKRecord) { changes.append((record.recordID, record)) }
    func delete(_ id: CKRecord.ID) { if records[id] != nil { changes.append((id, nil)) } }

    /// The latest change of each record after the first `seen` changes, and how many there are now.
    func changes(after seen: Int) -> News {
        let latest = Dictionary(changes.dropFirst(seen).map { ($0.id, $0.record) }, uniquingKeysWith: { $1 })
        return News(
            saved: latest.values.compactMap(\.self), deleted: latest.filter { $0.value == nil }.map(\.key),
            seen: changes.count)
    }
}

extension EnginelessStore {
    /// Fetches what is new, then sends what is queued, as the app does when it becomes active.
    func sync(with iCloud: ICloud) async throws {
        try await fetch(from: iCloud)
        try await send(to: iCloud)
    }
}
