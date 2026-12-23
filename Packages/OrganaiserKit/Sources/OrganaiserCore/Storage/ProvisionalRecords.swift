/// The records a device added by itself (`TrackerChange.saveProvisional`: default Statuses, imported records)
/// and that may still turn out to exist on the server: a syncing store keeps this next to its records.
///
/// - A provisional record never overwrites the server's, also when the user changed it here meanwhile.
/// - Until the first complete fetch nothing is known about the server, so a store uploads nothing
///   while `awaitsFetch` is true.
/// - The first complete fetch settles them (`settle`): a default Status the server does not have is dropped
///   if the server has any Statuses, because the user deleted it there. The rest is uploaded.
public struct ProvisionalRecords: Hashable, Codable, Sendable {
    private var ids: Set<TrackerRecordID> = []
    /// Whether the store has to fetch everything from the server before it uploads anything.
    public private(set) var awaitsFetch = false

    public init() {}

    public func contains(_ id: TrackerRecordID) -> Bool { ids.contains(id) }

    /// The device added the record by itself.
    public mutating func add(_ id: TrackerRecordID) {
        ids.insert(id)
        awaitsFetch = true
    }

    /// An Actor changed the record. Before the first complete fetch it stays provisional.
    public mutating func saved(_ id: TrackerRecordID) {
        if !awaitsFetch { ids.remove(id) }
    }

    /// The server has the record, or had it and deleted it: from now on it is an ordinary record.
    public mutating func serverHas(_ id: TrackerRecordID) {
        ids.remove(id)
    }

    /// Call after a complete fetch. `records` are all records of the device and `onServer` the ids of those
    /// the server has. Returns the records to remove and the records to upload. Those to upload stay
    /// provisional until `serverHas`, because another new device may upload its own at the same time.
    public mutating func settle(
        records: [TrackerRecordID: TrackerRecord], onServer: Set<TrackerRecordID>
    ) -> (dropped: [TrackerRecordID], toUpload: [TrackerRecordID]) {
        guard awaitsFetch else { return ([], []) }
        awaitsFetch = false
        ids = ids.filter { records[$0] != nil }
        guard onServer.contains(where: { $0.kind == .status }) else { return ([], Array(ids)) }

        // Backlog and Done cannot be deleted, so a server without them is only missing them: keep ours.
        let others = records.values.compactMap(\.status).filter { !ids.contains(TrackerRecord.status($0).id) }
        let rolesOfOthers = Set(others.compactMap(\.role))
        let defaults = Set(Status.defaults.map(\.id))
        let dropped = ids.filter { id in
            guard let status = records[id]?.status, defaults.contains(status.id) else { return false }
            return status.role.map(rolesOfOthers.contains) ?? true
        }
        ids.subtract(dropped)
        return (Array(dropped), Array(ids))
    }
}
