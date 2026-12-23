/// The records a device added by itself (`TrackerChange.saveProvisional`: default Statuses, imported records)
/// and that may still turn out to exist on the server: a syncing store keeps this next to its records.
///
/// - A provisional record never overwrites the server's, also when the user changed it here meanwhile.
/// - Until the first complete fetch nothing is known about the server, so a store uploads nothing
///   while `awaitsFetch` is true.
/// - The first complete fetch settles them (`settle`), each set of Statuses on its own: if the server has the
///   set, a Status the app added and the server does not have is dropped when its category has another Status,
///   because the user replaced it there. It stays while Tasks are in it: whether the user deleted it or the server
///   never had it (On Hold, a default of earlier versions) cannot be told apart. The rest is uploaded.
public struct ProvisionalRecords: Hashable, Codable, Sendable {
    private var ids: Set<TrackerRecordID> = []
    /// Those an Actor changed on this device since; nil when there are none.
    private var changed: Set<TrackerRecordID>?
    /// Whether the store has to fetch everything from the server before it uploads anything.
    public private(set) var awaitsFetch = false
    /// Whether one of them was not worked out from synced data, also once the server's version of it arrived: the rest
    /// of that fetch may still be missing. nil in files from before sprints.
    private var addedUnsynced: Bool?

    public init() {}

    /// Whether this device has yet to find out what the server has. The end of a sprint is provisional too, to let that
    /// of another device win, but it is worked out from data that was synced.
    public var awaitsFirstFetch: Bool {
        awaitsFetch && (addedUnsynced == true || ids.contains(where: Self.isUnsynced))
    }

    private static func isUnsynced(_ id: TrackerRecordID) -> Bool {
        id.kind != .sprintResult && id.kind != .activityEntry
    }

    public func contains(_ id: TrackerRecordID) -> Bool { ids.contains(id) }

    /// Whether the record is as the device added it.
    public func isUntouched(_ id: TrackerRecordID) -> Bool {
        ids.contains(id) && !(changed?.contains(id) ?? false)
    }

    /// The device added the record by itself.
    public mutating func add(_ id: TrackerRecordID) {
        ids.insert(id)
        awaitsFetch = true
        if Self.isUnsynced(id) { addedUnsynced = true }
    }

    /// An Actor changed the record. Before the first complete fetch it stays provisional.
    public mutating func saved(_ id: TrackerRecordID) {
        guard ids.contains(id) else { return }
        if awaitsFetch { changed = (changed ?? []).union([id]) } else { serverHas(id) }
    }

    /// The server has the record, or had it and deleted it: from now on it is an ordinary record.
    public mutating func serverHas(_ id: TrackerRecordID) {
        ids.remove(id)
        changed?.remove(id)
    }

    /// Call after a complete fetch. `records` are all records of the device and `onServer` the ids of those
    /// the server has. Returns the records to remove and the records to upload. Those to upload stay
    /// provisional until `serverHas`, because another new device may upload its own at the same time.
    public mutating func settle(
        records: [TrackerRecordID: TrackerRecord], onServer: Set<TrackerRecordID>
    ) -> (dropped: [TrackerRecordID], toUpload: [TrackerRecordID]) {
        guard awaitsFetch else { return ([], []) }
        awaitsFetch = false
        addedUnsynced = nil
        ids = ids.filter { records[$0] != nil }
        defer { changed = nil }

        // Every category keeps at least one Status, so a server without any is only missing it: keep ours.
        // The reserved Duplicate is no part of that: it stands in for no other Status, and always stays.
        let statuses = records.values.compactMap(\.status).filter { !$0.isDuplicate }
        let onServerSets = Set(statuses.filter { onServer.contains(TrackerRecord.status($0).id) }.map(\.projectID))
        let others = statuses.filter { !ids.contains(TrackerRecord.status($0).id) }
        let categories = Set(others.map { StatusSetCategory(projectID: $0.projectID, category: $0.category) })
        let dropped = ids.filter { id in
            // Only Statuses the app added: one the user made and this device imported is new to the server.
            guard let status = records[id]?.status, status.isDefault, !status.isDuplicate,
                  onServerSets.contains(status.projectID)
            else { return false }
            return categories.contains(StatusSetCategory(projectID: status.projectID, category: status.category))
                && !isInUse(status, records: records)
        }
        ids.subtract(dropped)
        return (Array(dropped), Array(ids))
    }

    /// Whether a Status that the server does not have stays, although the user may have deleted it on another device:
    /// Tasks are in it, or it is in the set of a Project and the user changed it here (say, renamed it).
    private func isInUse(_ status: Status, records: [TrackerRecordID: TrackerRecord]) -> Bool {
        guard let projectID = status.projectID else {
            return records.values.lazy.compactMap(\.task).contains {
                $0.projectID == nil && $0.statusID == status.id
            }
        }
        if changed?.contains(TrackerRecord.status(status).id) == true { return true }
        return records.values.lazy.compactMap(\.task).contains { task in
            // A Task from before Projects had their own Statuses points to the original.
            task.projectID == projectID
                && [task.statusID, Status.copyID(of: task.statusID, in: projectID)].contains(status.id)
        }
    }

    private struct StatusSetCategory: Hashable {
        let projectID: Project.ID?
        let category: StatusCategory
    }
}
